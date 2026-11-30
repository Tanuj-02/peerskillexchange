# SkillSwap system architecture diagram

Open `skill-swap-system-architecture.excalidraw` in [Excalidraw](https://excalidraw.com/) with **Open** or `Ctrl+O`. All cards, labels, arrows, and logos are editable vector elements. The PNG is a layout preview made with a simple local renderer; Excalidraw is the authoritative rendering.

The diagram describes the local Docker demo. Learners use React browsers through Nginx to reach the Spring Boot API. Video, audio, and screen share use direct browser WebRTC when network conditions permit. MySQL stores durable application data, Redis caches board projections and presence, and Kafka carries ordered board operations and AI jobs. The AI worker sends saved notes or opted-in captions to Groq and stores the result in MySQL. Mailpit is used only for local signup email.

Vector logo elements were adapted from these [Excalidraw Libraries](https://libraries.excalidraw.com/) entries, which the library directory lists under the MIT License:

- **Docker, Kafka:** [IT Logos by Pierre Clainchard](https://github.com/excalidraw/excalidraw-libraries/blob/main/libraries/pclainchard/it-logos.excalidrawlib)
- **Nginx, Redis:** [Software Logos by drwnio.polyrand.net](https://github.com/excalidraw/excalidraw-libraries/blob/main/libraries/drwnio/drwnio.excalidrawlib)
- **MySQL:** [IT Logos by Selanas](https://github.com/excalidraw/excalidraw-libraries/blob/main/libraries/selanas/it-logos.excalidrawlib)

The React symbols and Spring Boot badge were drawn as native Excalidraw shapes. The editable `.excalidraw` file contains every logo element, so it does not need the source library files to open.
