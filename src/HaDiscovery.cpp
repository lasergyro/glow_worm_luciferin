/*
  HaDiscovery.cpp - Standalone Home Assistant MQTT auto-discovery

  Fork-local addition, not present upstream. See include/HaDiscovery.h for why
  it is a separate translation unit.
*/

#include "HaDiscovery.h"
#include "NetManager.h"

String haAvailabilityTopic = "lights/glowwormluciferin/status";

void haRegisterWill() {
  BootstrapManager::setMQTTWill(haAvailabilityTopic.c_str(), "offline", 1, true, true);
}

void haSwapTopic(const String &customtopic) {
  haAvailabilityTopic.replace(netManager.BASE_TOPIC, customtopic);
}

/**
 * Publish a Home Assistant MQTT discovery payload so this device shows up as
 * an RGB MQTT light without needing the Firefly Luciferin companion app.
 * Retained so HA picks it up after restart. Re-published on every (re)connect;
 * the broker only keeps the latest retained value.
 */
void haPublishDiscovery() {
  if (mqttIP.length() == 0) return;
  String macNoColons = MAC;
  macNoColons.replace(":", "");
  if (macNoColons.length() == 0) return;
  String uniqueId = "glowworm_" + macNoColons;
  String configTopic = "homeassistant/light/" + uniqueId + "/config";
  String payload;
  payload.reserve(640);
  payload += F("{\"name\":\"");
  payload += deviceName;
  payload += F("\",\"unique_id\":\"");
  payload += uniqueId;
  payload += F("\",\"schema\":\"json\",\"state_topic\":\"");
  payload += netManager.lightStateTopic;
  payload += F("\",\"command_topic\":\"");
  payload += netManager.lightSetTopic;
  payload += F("\",\"availability_topic\":\"");
  payload += haAvailabilityTopic;
  payload += F("\",\"payload_available\":\"online\",\"payload_not_available\":\"offline");
  payload += F("\",\"brightness\":true,\"supported_color_modes\":[\"rgb\"],\"optimistic\":false,\"retain\":false,\"device\":{\"identifiers\":[\"");
  payload += MAC;
  payload += F("\"],\"name\":\"");
  payload += deviceName;
  payload += F("\",\"manufacturer\":\"DPsoftware\",\"model\":\"Glow Worm Luciferin\",\"sw_version\":\"");
  payload += VERSION;
  payload += F("\"}}");
  BootstrapManager::publish(configTopic.c_str(), payload.c_str(), true);
}

void haOnConnect() {
  haPublishDiscovery();
  // Counterpart to the last will registered in setup(): mark ourselves online
  // now that the connection is up.
  if (mqttIP.length() > 0) {
    BootstrapManager::publish(haAvailabilityTopic.c_str(), "online", true);
  }
}
