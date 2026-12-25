#ifndef RUNNER_INTEGRITY_H_
#define RUNNER_INTEGRITY_H_

#include <string>

// Windows starts an executable stored under a low integrity label with fewer
// rights. Such a process cannot write %APPDATA% or see ordinary processes.
// Folders, including some desktops, can pass this label on to new children.

// Whether this process runs below the normal (medium) integrity level.
bool RunsBelowNormalIntegrity();

// Give a folder created by this app the normal level when it inherited a lower
// one. Later children inherit it. Returns false if the level is still too low.
bool EnsureNormalIntegrity(const std::wstring& directory);

// Only a new "FlowTrace-update-*" sibling of the installation qualifies.
bool PrepareUpdateDirectory(const std::wstring& directory);

// Restore the normal level of the folder this program runs from. A restricted
// program stays restricted even when elevated, so Windows' own icacls does it
// after the user approves. Shared folders such as the desktop are refused.
bool RepairInstallation();

#endif  // RUNNER_INTEGRITY_H_
