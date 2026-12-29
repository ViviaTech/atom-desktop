#pragma once

// Headless batch writer for KConfig files (`atom-settings --kconfig-batch`), invoked by atom/kde.py
// to coalesce multi-key writes into a single KConfig::sync() instead of spawning kwriteconfig6 per key.
// Reads one JSON object from stdin:
//   {"file": "/abs/path/to/rc", "notify": false, "groups": [[["Group", "Subgroup"], {"Key": "Val", "Del": null}]]}
namespace KConfigBatch {

int run();

} // namespace KConfigBatch
