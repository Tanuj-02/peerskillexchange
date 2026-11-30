param(
    [Parameter(Mandatory=$true)][long]$RoomId,
    [Parameter(Mandatory=$true)][string]$Username,
    [Parameter(Mandatory=$true)][string]$Password,
    [string]$BaseUrl = 'http://localhost:5173'
)

$ErrorActionPreference = 'Stop'
$login = Invoke-RestMethod -Uri "$BaseUrl/api/auth/login" -Method Post -ContentType 'application/json' -Body (@{usernameOrEmail=$Username;password=$Password} | ConvertTo-Json)
$headers = @{Authorization="Bearer $($login.token)"}
$samples = [System.Collections.Generic.List[double]]::new()
$errors = 0
for ($i = 0; $i -lt 14; $i++) {
    $body = @{
        operationId = [guid]::NewGuid().ToString(); type = 'STROKE'
        points = @(@{x=0.1;y=0.1},@{x=0.2;y=0.2})
        color = '#112233'; width = 3
    } | ConvertTo-Json -Depth 5 -Compress
    $watch = [Diagnostics.Stopwatch]::StartNew()
    try {
        $null = Invoke-RestMethod -Uri "$BaseUrl/api/rooms/$RoomId/operations" -Method Post -Headers $headers -ContentType 'application/json' -Body $body
    } catch {
        $errors++
    } finally {
        $watch.Stop()
    }
    if ($i -ge 2) { $samples.Add($watch.Elapsed.TotalMilliseconds) }
}
$ordered = @($samples | Sort-Object)
function Percentile([double]$part) {
    return [math]::Round($ordered[[math]::Ceiling($ordered.Count * $part) - 1], 1)
}
$totalMs = ($samples | Measure-Object -Sum).Sum
[Console]::WriteLine("Workload: 12 sequential two-point strokes after two warmups")
[Console]::WriteLine("Successes: $(14 - $errors); errors: $errors")
[Console]::WriteLine("p50: $(Percentile 0.50) ms; p95: $(Percentile 0.95) ms; p99: $(Percentile 0.99) ms")
[Console]::WriteLine("Throughput: $([math]::Round(12000 / $totalMs, 2)) requests/s")
if ($errors -gt 0) { exit 1 }
