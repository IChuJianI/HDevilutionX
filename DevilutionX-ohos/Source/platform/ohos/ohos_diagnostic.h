#pragma once

#include <string>

namespace devilution {

/**
 * @brief Writes a crash report next to run.log and keeps the platform dump.
 *
 * HarmonyOS gives the player no way to read hilog, so a signal that kills the
 * engine has to leave its own evidence behind before the platform handles it.
 * @param prefPath Directory returned by `paths::PrefPath()`.
 */
void InstallOhosDiagnostics(const std::string &prefPath);

} // namespace devilution
