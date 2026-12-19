# Homeserver + WhatsApp bridge

```sh
docker compose up -d
```

- Synapse: http://localhost:8008 (server name `localhost`)
- Register a user in the app against `http://localhost:8008` (open registration in dev). Register `admin` to get bridge admin rights.
- Pair WhatsApp: DM `@whatsappbot:localhost` and send `login`.

## Self-hosting checklist
1. Set `server_name` in `docker/synapse/homeserver.yaml`, and the matching `homeserver.domain`, `bridge.permissions`
   in `docker/mautrix-whatsapp/config.yaml` and the user regexes in `docker/appservices/whatsapp.yaml`.
2. Replace `as_token`/`hs_token` (same values in both files) and the Postgres password
   (`.env` + `homeserver.yaml` + bridge `database.uri`).
3. Set `enable_registration: false`.
4. Put a TLS reverse proxy in front of port 8008 and update `public_baseurl`.

## Push gateway (Sygnal, optional)
1. Firebase console > Project settings > Service accounts > Generate new private key; save it as
   `docker/sygnal/secrets/fcm-service-account.json` (gitignored).
2. Set `project_id` in `docker/sygnal/sygnal.yaml` (and enable the iOS/APNs block if needed).
3. `docker compose --profile push up -d sygnal`
4. The app's default push gateway URL is `http://localhost:5001/_matrix/push/v1/notify`. It works because Sygnal shares
   Synapse's network namespace, so `localhost:5001` is Sygnal from both the host and Synapse. For a public deployment,
   put an HTTPS reverse proxy in front and change `pushNotificationsGatewayUrl` in `lib/config/setting_keys.dart`.

Ports are published on 127.0.0.1 only (`BIND_ADDRESS` in `.env`).

## Create the bridge admin account
```sh
scripts/create-matrix-user.sh admin          # prompts for a password -> @admin:localhost
scripts/create-matrix-user.sh alice secret   # any other user
```
