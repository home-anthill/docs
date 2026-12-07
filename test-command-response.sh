#!/bin/zsh
set -euo pipefail

host='localhost'
port=1883
mqtt_user='device_pubsub'
mqtt_password='DevicePassword1!'
mongo_url=${MONGODB_URL:-'mongodb://127.0.0.1:27017/?serverSelectionTimeoutMS=5000'}

if (( $# == 0 )); then
  print -u2 "Usage: $0 <registration-api-token> | <profile-id>=<registration-api-token> ..."
  exit 2
fi

for tool in mongosh jq mosquitto_sub mosquitto_pub openssl; do
  command -v "$tool" >/dev/null || { print -u2 "Missing required tool: $tool"; exit 1; }
done

controllers=$(mongosh --norc --quiet "$mongo_url" --eval '
  const devices = db.getSiblingDB("controllers").controllers.aggregate([
    {$group: {_id: "$deviceUuid", owner: {$first: "$profileOwnerId"}, model: {$first: "$model"}}},
    {$sort: {owner: 1, _id: 1}}
  ]).toArray();
  print(JSON.stringify(devices.map(device => ({
    uuid: device._id, owner: String(device.owner), model: device.model
  }))));
')
if ! jq -e 'length > 0 and all(.[];
  (.uuid | test("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$")) and
  (.owner | test("^[0-9a-f]{24}$"))
)' <<< "$controllers" >/dev/null; then
  print -u2 'No usable controller devices found in controllers.controllers.'
  exit 1
fi

printf 'Local MQTT broker %s:%s, account %s\n' "$host" "$port" "$mqtt_user"
jq -r '.[] | "  \(.uuid)  \(.model)  (profile \(.owner))"' <<< "$controllers"

mqtt_args=(-h "$host" -p "$port" -u "$mqtt_user" -P "$mqtt_password" -V mqttv5)

typeset -A owner_by_device tokens_by_owner
topics=()
while IFS=$'\t' read -r device_uuid owner; do
  owner_by_device[$device_uuid]=$owner
  topics+=(-t "devices/$device_uuid/values")
done < <(jq -r '.[] | [.uuid, .owner] | @tsv' <<< "$controllers")

owners=(${(u)owner_by_device[@]})
if (( $# == 1 && ${#owners} == 1 )) && [[ "$1" != *=* && -n "$1" ]]; then
  tokens_by_owner[$owners[1]]=$1
else
  for entry in "$@"; do
    owner=${entry%%=*}
    token=${entry#*=}
    if [[ "$entry" != *=* || -z "$token" ]] || (( ! ${owners[(Ie)$owner]} )); then
      print -u2 'Supply each token as <profile-id>=<registration-api-token> for the listed profiles.'
      exit 2
    fi
    tokens_by_owner[$owner]=$token
  done
fi
for owner in "${owners[@]}"; do
  if [[ -z ${tokens_by_owner[$owner]:-} ]]; then
    printf 'Missing registration API token for profile %s.\n' "$owner" >&2
    exit 2
  fi
done

reply_to_command() {
  local device_uuid=$1 request=$2 command_id result timestamp signature ack owner
  owner=${owner_by_device[$device_uuid]}
  command_id=$(jq -er '.commandId | select(type == "string" and test("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$"))' <<< "$request") || return
  result=$(jq -ec '
    {
      status: "confirmed",
      appliedValues: (.batch | fromjson | map({
        featureUuid,
        value: .payload.value
      })),
      message: "Local simulator: command confirmed"
    }
  ' <<< "$request") || return
  timestamp=$(date +%s)
  signature=$(
    printf '%s\n%s\n%s\n%s\n%s' \
      'controller-ack' "$device_uuid" "$command_id" "$timestamp" "$result" |
      openssl dgst -sha256 -hmac "${tokens_by_owner[$owner]}" |
      awk '{print $NF}'
  ) || return
  ack=$(printf '{"deviceUuid":"%s","commandId":"%s","timestamp":%s,"result":%s,"signature":"%s"}' \
    "$device_uuid" "$command_id" "$timestamp" "$result" "$signature")
  mosquitto_pub "${mqtt_args[@]}" -q 1 \
    -t "devices/$device_uuid/acks/$command_id" -m "$ack" || return
  printf 'Acknowledgment published for device %s, command %s.\n' "$device_uuid" "$command_id"
}

printf 'Listening for controller commands. Press Ctrl-C to stop.\n'
mosquitto_sub "${mqtt_args[@]}" "${topics[@]}" -F '%t %p' -R |
  while IFS= read -r line; do
    topic=${line%% *}
    device_uuid=${topic#devices/}
    device_uuid=${device_uuid%/values}
    if [[ -n ${owner_by_device[$device_uuid]:-} ]]; then
      reply_to_command "$device_uuid" "${line#* }" ||
        printf 'Could not acknowledge a message on %s.\n' "$topic" >&2
    fi
  done
