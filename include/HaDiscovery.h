/*
  HaDiscovery.h - Standalone Home Assistant MQTT auto-discovery

  Fork-local addition, not present upstream. It lives in its own translation
  unit on purpose: upstream rewrites NetManager.cpp heavily, so keeping the
  payload construction out of that file reduces every future merge to a handful
  of one-line call sites. See plan/ha-discovery.md.
*/

#ifndef GLOW_WORM_LUCIFERIN_HA_DISCOVERY_H
#define GLOW_WORM_LUCIFERIN_HA_DISCOVERY_H

#include <Arduino.h>

/**
 * Retained availability topic, also registered as the MQTT last will so the
 * broker flags the device offline when it drops without a clean disconnect.
 * Mirrors the shape of NetManager's own topics and is rewritten alongside them
 * by haSwapTopic().
 */
extern String haAvailabilityTopic;

/** Register the last will. Call before bootstrapSetup(), after topics swap. */
void haRegisterWill();

/** Rewrite the availability topic root. Call from NetManager::swapTopicReplace(). */
void haSwapTopic(const String &customtopic);

/** Publish the retained HA discovery config. Call after a topic swap. */
void haPublishDiscovery();

/** Publish discovery plus the retained "online". Call on every MQTT (re)connect. */
void haOnConnect();

#endif //GLOW_WORM_LUCIFERIN_HA_DISCOVERY_H
