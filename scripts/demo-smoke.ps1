param(
    [string]$BaseUrl = 'http://localhost:5173',
    [string]$MailpitUrl = 'http://localhost:8025',
    [switch]$TestRecovery
)

$ErrorActionPreference = 'Stop'
$api = $BaseUrl.TrimEnd('/') + '/api'
$mail = $MailpitUrl.TrimEnd('/')
$suffix = [guid]::NewGuid().ToString('N').Substring(0, 10)
$password = 'Demo!' + [guid]::NewGuid().ToString('N').Substring(0, 16)

function Request($method, $path, $body = $null, $token = $null) {
    $headers = @{}
    if ($token) { $headers.Authorization = "Bearer $token" }
    $args = @{ Uri = "$api$path"; Method = $method; Headers = $headers }
    if ($null -ne $body) {
        $args.ContentType = 'application/json'
        $args.Body = ConvertTo-Json -InputObject $body -Depth 12 -Compress
    }
    return Invoke-RestMethod @args
}

function RegisterAndLogin($name) {
    $username = "demo_${name}_$suffix"
    $email = "$username@example.test"
    $null = Request 'Post' '/auth/register' @{
        username = $username; email = $email; password = $password
        name = "Demo $name"; bio = 'Local smoke test'; college = 'Demo University'
        profilePicture = ''
    }
    $deadline = (Get-Date).AddSeconds(20)
    $messageId = $null
    do {
        $messages = (Invoke-RestMethod -Uri "$mail/api/v1/messages").messages
        $messageId = ($messages | Where-Object { @($_.To | ForEach-Object Address) -contains $email } | Select-Object -First 1).ID
        if (-not $messageId) { Start-Sleep -Milliseconds 300 }
    } while (-not $messageId -and (Get-Date) -lt $deadline)
    if (-not $messageId) { throw "Verification email was not delivered for $username" }
    $message = Invoke-RestMethod -Uri "$mail/api/v1/message/$messageId"
    $match = [regex]::Match($message.Text, '(?<!\d)\d{6}(?!\d)')
    if (-not $match.Success) { throw "Verification code was not found for $username" }
    $null = Request 'Get' "/auth/verify-email?email=$([uri]::EscapeDataString($email))&code=$($match.Value)"
    $login = Request 'Post' '/auth/login' @{ usernameOrEmail = $username; password = $password }
    if (-not $login.token) { throw "Login returned no token for $username" }
    $profile = Request 'Get' '/users/me' $null $login.token
    if ($profile.username -ne $username) { throw "Profile mismatch for $username" }
    return @{ username = $username; id = $profile.id; token = $login.token }
}

$health = Invoke-RestMethod -Uri "$BaseUrl/health"
if ($health -ne 'OK') { throw 'API health check failed through frontend proxy' }
$alice = RegisterAndLogin 'alice'
$bob = RegisterAndLogin 'bob'

$null = Request 'Post' '/skills/add' @{ canTeach = @('java'); wantsToLearn = @('react') } $alice.token
$null = Request 'Post' '/skills/add' @{ canTeach = @('react'); wantsToLearn = @('java') } $bob.token
$exchange = Request 'Post' '/exchange-requests/create' @{
    receiverId = $bob.id; message = 'Local collaboration demo'
    canTeach = @('java'); wantToLearn = @('react')
} $alice.token
if ($exchange.status -ne 'PENDING') { throw 'Exchange request was not pending' }
$accepted = Request 'Put' "/exchange-requests/$($exchange.id)/accept" $null $bob.token
if ($accepted.status -ne 'ACCEPTED') { throw 'Exchange request was not accepted' }

$room = Request 'Post' '/rooms' @{ exchangeRequestId = $exchange.id } $alice.token
$null = Request 'Post' "/rooms/$($room.id)/join" $null $bob.token
$strokeId = [guid]::NewGuid().ToString()
$stroke = Request 'Post' "/rooms/$($room.id)/operations" @{
    operationId = $strokeId; type = 'STROKE'
    points = @(@{x=0.1;y=0.1},@{x=0.8;y=0.8}); color = '#112233'; width = 3
} $alice.token
$shape = Request 'Post' "/rooms/$($room.id)/operations" @{
    operationId = [guid]::NewGuid().ToString(); type = 'SHAPE'; shape = 'RECTANGLE'
    points = @(@{x=0.2;y=0.2},@{x=0.6;y=0.6}); color = '#445566'; width = 4
} $bob.token
if ($stroke.sequenceNumber -ne 1 -or $shape.sequenceNumber -ne 2) { throw 'Board operations were not ordered' }
$board = Request 'Get' "/rooms/$($room.id)/board" $null $bob.token
if ($board.sequenceNumber -ne 2 -or $board.strokes.Count -ne 2) { throw 'Board projection did not contain both users items' }

if ($TestRecovery) {
    $projectionKey = "pse:board:$($room.id):projection"
    $null = docker exec pse-demo-redis-1 redis-cli DEL $projectionKey
    if ($LASTEXITCODE -ne 0) { throw 'Could not remove the demo room cache key' }
    $rebuilt = Request 'Get' "/rooms/$($room.id)/board" $null $alice.token
    if ($rebuilt.source -ne 'database' -or $rebuilt.strokes.Count -ne 2) {
        throw 'Board did not rebuild from durable storage after Redis cache loss'
    }
    $compose = @('--env-file', (Join-Path $PSScriptRoot '..\.env.compose.local'),
        '-f', (Join-Path $PSScriptRoot '..\compose.demo.yml'))
    foreach ($service in @('mysql', 'kafka', 'redis', 'api')) {
        docker compose @compose restart $service | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Could not restart $service" }
        $deadline = (Get-Date).AddSeconds(90)
        do {
            Start-Sleep -Seconds 2
            $health = docker inspect -f '{{.State.Health.Status}}' "pse-demo-$service-1"
        } while ($health -ne 'healthy' -and (Get-Date) -lt $deadline)
        if ($health -ne 'healthy') { throw "$service did not recover after restart" }
    }
    $afterRestart = Request 'Get' "/rooms/$($room.id)/board" $null $bob.token
    if ($afterRestart.sequenceNumber -ne 2 -or $afterRestart.strokes.Count -ne 2) {
        throw 'Board changed after container restarts'
    }
}

$call = Request 'Post' "/rooms/$($room.id)/calls" $null $alice.token
$null = Request 'Post' "/rooms/$($room.id)/calls/$($call.id)/notes" @{
    requestId = [guid]::NewGuid().ToString(); content = 'Alice explained Java interfaces. Bob practiced one implementation.'
} $alice.token
$null = Request 'Post' "/rooms/$($room.id)/calls/$($call.id)/end" $null $bob.token
$job = Request 'Post' "/rooms/$($room.id)/calls/$($call.id)/ai/jobs" @{
    requestId = [guid]::NewGuid().ToString()
} $alice.token
$deadline = (Get-Date).AddSeconds(70)
do {
    Start-Sleep -Seconds 2
    $job = Request 'Get' "/rooms/$($room.id)/calls/$($call.id)/ai/jobs/latest" $null $bob.token
} while ($job.status -in @('QUEUED','RUNNING') -and (Get-Date) -lt $deadline)
if ($job.status -ne 'SUCCEEDED') { throw "AI job ended in $($job.status)" }
if (-not $job.summary -or $job.questions.Count -ne 3) { throw 'AI output was incomplete' }

[pscustomobject]@{
    Result = 'PASS'; RoomId = $room.id; BoardSequence = $board.sequenceNumber
    BoardItems = $board.strokes.Count; CallId = $call.id; AiStatus = $job.status
    PracticeQuestions = $job.questions.Count; RecoveryChecked = [bool]$TestRecovery
} | Format-List
