# AGENTS.md

Use ASCII hyphen-minus (U+002D, `-`) for minus signs in project files. Replace Unicode minus signs (U+2212) with ASCII hyphen-minus when editing.

Assume the current design and data format in code changes and explanations. Omit legacy compatibility, fallbacks, and migration paths unless the user explicitly requests them.

This file provides guidance to AI agents when working with code in this repository.

## Repository Purpose

This is the **documentation repository** for the home-anthill project — an IoT home automation system that uses ESP32 microcontrollers controlled via a Kubernetes-based microservice backend. This repo contains no application code; it holds guides, diagrams, images, and Postman collections.

## Project Architecture

home-anthill is a multi-repo project. The full list of repos is in `download-full-project.sh`. Key components:

- **Backend microservices** (Go, built with `make`): `api-server`, `api-devices`, `admission`
- **Backend services** (Rust, built with `make`): `register`, `producer`, `consumer`, `alarm-api`, `alarm-receiver`, `alarm-notifier`
- **Frontend**: `gui` (Node.js/npm)
- **Mobile**: `app` (Android/Kotlin)
- **ESP32 firmwares**: `firmwares` repo (Arduino IDE, C++), configured via `esp32-configurator` (Python/Poetry)
- **Custom hardware**: `kicad/` checkout (GitHub repository: `PCBs`) contains KiCad projects for the custom printed circuit boards used to assemble the ESP32 devices that run the firmwares. Consult the matching PCB schematic and board layout when documenting wiring, GPIO assignments, sensor connections, or firmware installation.
- **Infrastructure**: `deployer` (Helm charts), `mosquitto` (MQTT broker config), `sharded-mongodb-compose` (local MongoDB sharded cluster)

**Infrastructure stack**: MongoDB (Atlas for prod, Docker sharded cluster locally), RabbitMQ, Mosquitto (MQTT), Redis, K3s (Kubernetes), NGINX Gateway Fabric, Cilium (CNI, kube-proxy replacement, LoadBalancer IPAM/L2 announcements), cert-manager.

## Key Documentation Files

- `local-development.md` — Full local dev setup (Docker containers, microservices, OAuth2, Bruno)
- `hetzner-install.md` — Production Kubernetes deployment on Hetzner Cloud
- `firmwares-install.md` — Hardware wiring, Arduino IDE setup, firmware flashing
- `diagrams/` — Architecture and sequence diagrams (draw.io source + PNG exports)
- `bruno-collections/home-anthill.yml` — Bruno API collection for testing (covers `api-server`, `admission`, and `alarm-api` endpoints)
- `fill-local-db.sh` — Helper script to seed local MongoDB through running `api-server` and `admission` services
- `download-full-project.sh` — Clones the service repositories for the full workspace

## MQTT Test Utilities

- Run `./test-command-response.sh '<REGISTRATION_API_TOKEN>'` from `docs/` to test GUI and Android command acknowledgments without firmware. It discovers controller devices in local MongoDB, listens for their commands, and publishes signed simulated replies. Use the token printed under **Regenerated profile apiToken** by `fill-local-db.sh`. If multiple profiles are listed, pass one `'<PROFILE_ID>=<REGISTRATION_API_TOKEN>'` argument per profile. See section 14 of `local-development.md`.
- `test-mqtt-reboot.sh` sends a signed MQTT reboot command to a registered `ac-lg` ESP32. Configure the broker, device UUID, reboot feature UUID, and MAC before running it. Run it only when the user has authorized restarting the specific device.

## Conventions

- Diagrams are maintained as `.drawio` files with exported `.png` versions in `diagrams/`
- Documentation references raw GitHub URLs for images (e.g., `https://raw.githubusercontent.com/home-anthill/docs/master/...`)
- The project uses `master` as the main branch but active development happens on `develop`

## Local Data Seeding

- `fill-local-db.sh` starts the app OAuth2 browser flow, then reads the issued app login code from local MongoDB and exchanges it for a mobile JWT. It does not accept manual JWT/cookie arguments.
- The script runs preflight checks for MongoDB, Mosquitto, Redis, GUI, `api-server`, `admission`, `alarm-api`, `register`, and `api-devices`, then asks for confirmation before opening the browser.
- After initial confirmation and before OAuth login, it deletes all documents from `sensors.sensors`, `controllers.controllers`, and `api-server` collections `homes`, `rooms`, `refresh_tokens`, `app_login_codes`, and `devices`, retaining collections and indexes. It preserves profiles and empties their `homes` and `devices` arrays. Cleanup failure stops login and seeding.
- The script defaults to `LOGIN_SERVER=http://localhost:4200`, `API_SERVER=http://localhost:8082`, `ADMISSION_SERVER=http://localhost:8099`, `ALARM_SERVER=http://localhost:8089`, `REGISTER_SERVER=http://localhost:8000`, `API_DEVICES_HOST=localhost`, `API_DEVICES_PORT=50051`, `MOSQUITTO_HOST=localhost`, `MOSQUITTO_PORT=1883`, `REDIS_HOST=localhost`, `REDIS_PORT=6379`, and `MONGODB_URL=mongodb://localhost:27017`; override those environment variables before running if needed.
- It regenerates the profile `apiToken`, creates one home with four rooms, asks for confirmation, registers supported devices through `admission`, leaves one random device unassigned, and assigns all other devices to random rooms. Device names are set to their model during the home/room assignment update.
- Seed device models match the ten networked Arduino firmwares: `lux-temp-hum`, `pm`, `motion`, `airquality-airpressure`, `ph`, `water-level`, `ac-lg`, `ac-beko`, `thermostat`, and `thermocouple-mcp9601`. Keep their feature names, order, units, specs, and controller enum values aligned with each firmware's `buildFeatures()`. The MCP9600 simulator does not register with the platform.

## Current documentation boundaries

- ESP32-S3 is the only supported device board family. Arduino builds use `esp32:esp32:esp32s3`; the MCP9600 simulator uses ESP-IDF separately and is built by the separate `simulator-build` CI job with ESP-IDF v5.5.4.
- `PROJECT_ANALYSIS.md` describes current source behavior, known gaps, and verification limits. Distinguish source inspection from executed tests and hardware verification.
- Agent guidance lives in root and service-specific `AGENTS.md` files.
- The central hardware installation guide is awaiting a separate update. Use per-firmware README wiring/configuration tables for current details; do not silently treat legacy central wiring instructions as current.
