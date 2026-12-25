#include "integrity.h"

#include <windows.h>

#include <aclapi.h>
#include <sddl.h>
#include <shellapi.h>
#include <shlobj.h>

#include <vector>

namespace {
DWORD Level(PSID sid) {
  return *::GetSidSubAuthority(sid, *::GetSidSubAuthorityCount(sid) - 1u);
}

// An unlabelled object counts as medium. Errors return false.
bool ReadLevel(const std::wstring& path, DWORD* level) {
  PACL sacl = nullptr;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (::GetNamedSecurityInfoW(path.c_str(), SE_FILE_OBJECT,
                              LABEL_SECURITY_INFORMATION, nullptr, nullptr,
                              nullptr, &sacl, &descriptor) != ERROR_SUCCESS) {
    return false;
  }
  *level = SECURITY_MANDATORY_MEDIUM_RID;
  for (DWORD i = 0; sacl != nullptr && i < sacl->AceCount; ++i) {
    void* ace = nullptr;
    if (::GetAce(sacl, i, &ace) &&
        static_cast<ACE_HEADER*>(ace)->AceType ==
            SYSTEM_MANDATORY_LABEL_ACE_TYPE) {
      *level = Level(&static_cast<SYSTEM_MANDATORY_LABEL_ACE*>(ace)->SidStart);
      break;
    }
  }
  ::LocalFree(descriptor);
  return true;
}
}  // namespace

bool RunsBelowNormalIntegrity() {
  HANDLE token = nullptr;
  if (!::OpenProcessToken(::GetCurrentProcess(), TOKEN_QUERY, &token)) {
    return false;
  }
  DWORD size = 0;
  ::GetTokenInformation(token, TokenIntegrityLevel, nullptr, 0, &size);
  std::vector<BYTE> buffer(size);
  const bool read = size != 0 &&
                    ::GetTokenInformation(token, TokenIntegrityLevel,
                                          buffer.data(), size, &size);
  ::CloseHandle(token);
  return read &&
         Level(reinterpret_cast<TOKEN_MANDATORY_LABEL*>(buffer.data())
                   ->Label.Sid) < SECURITY_MANDATORY_MEDIUM_RID;
}

bool EnsureNormalIntegrity(const std::wstring& directory) {
  DWORD level = 0;
  if (!ReadLevel(directory, &level)) return false;
  if (level >= SECURITY_MANDATORY_MEDIUM_RID) return true;
  PSECURITY_DESCRIPTOR descriptor = nullptr;
  if (!::ConvertStringSecurityDescriptorToSecurityDescriptorW(
          L"S:(ML;OICI;NW;;;ME)", SDDL_REVISION_1, &descriptor, nullptr)) {
    return false;
  }
  BOOL present = FALSE;
  BOOL defaulted = FALSE;
  PACL sacl = nullptr;
  std::wstring path = directory;
  const bool changed =
      ::GetSecurityDescriptorSacl(descriptor, &present, &sacl, &defaulted) &&
      present &&
      ::SetNamedSecurityInfoW(path.data(), SE_FILE_OBJECT,
                              LABEL_SECURITY_INFORMATION, nullptr, nullptr,
                              nullptr, sacl) == ERROR_SUCCESS;
  ::LocalFree(descriptor);
  return changed && ReadLevel(directory, &level) &&
         level >= SECURITY_MANDATORY_MEDIUM_RID;
}

bool PrepareUpdateDirectory(const std::wstring& directory) {
  std::vector<wchar_t> buffer(32768);
  DWORD count = ::GetModuleFileNameW(nullptr, buffer.data(),
                                     static_cast<DWORD>(buffer.size()));
  if (count == 0 || count >= buffer.size()) return false;
  const std::wstring executable(buffer.data(), count);
  count = ::GetFullPathNameW(directory.c_str(),
                             static_cast<DWORD>(buffer.size()), buffer.data(),
                             nullptr);
  if (count == 0 || count >= buffer.size()) return false;
  const std::wstring path(buffer.data(), count);
  // <parent>\<installation>\flowtrace.exe and <parent>\FlowTrace-update-*
  const auto file = executable.find_last_of(L'\\');
  if (file == std::wstring::npos || file == 0) return false;
  const auto install = executable.find_last_of(L'\\', file - 1);
  const auto leaf = path.find_last_of(L'\\');
  const std::wstring prefix = L"FlowTrace-update-";
  if (install == std::wstring::npos || leaf != install ||
      ::CompareStringOrdinal(path.c_str(), static_cast<int>(leaf),
                             executable.c_str(), static_cast<int>(install),
                             TRUE) != CSTR_EQUAL ||
      path.compare(leaf + 1, prefix.size(), prefix) != 0) {
    return false;
  }
  const DWORD attributes = ::GetFileAttributesW(path.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES ||
      (attributes & FILE_ATTRIBUTE_DIRECTORY) == 0 ||
      (attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) {
    return false;
  }
  return EnsureNormalIntegrity(path);
}

bool RepairInstallation() {
  std::vector<wchar_t> buffer(32768);
  const DWORD count = ::GetModuleFileNameW(
      nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
  if (count == 0 || count >= buffer.size()) return false;
  std::wstring directory(buffer.data(), count);
  directory.resize(directory.find_last_of(L'\\'));
  if (directory.size() <= 3 ||
      ::GetFileAttributesW((directory + L"\\release-manifest.json").c_str()) ==
          INVALID_FILE_ATTRIBUTES) {
    return false;
  }
  for (const auto& id : {FOLDERID_Desktop, FOLDERID_Documents,
                         FOLDERID_Downloads, FOLDERID_Profile}) {
    PWSTR known = nullptr;
    const bool same =
        SUCCEEDED(::SHGetKnownFolderPath(id, 0, nullptr, &known)) &&
        ::CompareStringOrdinal(known, -1, directory.c_str(), -1, TRUE) ==
            CSTR_EQUAL;
    ::CoTaskMemFree(known);
    if (same) return false;
  }
  const UINT length =
      ::GetSystemDirectoryW(buffer.data(), static_cast<UINT>(buffer.size()));
  if (length == 0 || length >= buffer.size()) return false;
  const std::wstring tool =
      std::wstring(buffer.data(), length) + L"\\icacls.exe";
  const std::wstring arguments =
      L"\"" + directory + L"\" /setintegritylevel (OI)(CI)M /T /C /Q";
  SHELLEXECUTEINFOW info = {};
  info.cbSize = sizeof(info);
  info.fMask = SEE_MASK_NOCLOSEPROCESS;
  info.lpVerb = L"runas";
  info.lpFile = tool.c_str();
  info.lpParameters = arguments.c_str();
  info.nShow = SW_HIDE;
  if (!::ShellExecuteExW(&info) || info.hProcess == nullptr) return false;
  ::WaitForSingleObject(info.hProcess, INFINITE);
  ::CloseHandle(info.hProcess);
  DWORD level = 0;
  return ReadLevel(directory + L"\\flowtrace.exe", &level) &&
         level >= SECURITY_MANDATORY_MEDIUM_RID;
}
