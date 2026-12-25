#include "flutter_window.h"

#include <optional>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "integrity.h"
#include "utils.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             const std::wstring& data_directory, bool isolated)
    : project_(project), data_directory_(data_directory), isolated_(isolated) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  runtime_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.flowtrace/windows-runtime",
          &flutter::StandardMethodCodec::GetInstance());
  runtime_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "setMaterial") {
          const auto* values =
              std::get_if<flutter::EncodableMap>(call.arguments());
          const auto flag = [values](const char* name) {
            if (values == nullptr) return false;
            const auto found = values->find(flutter::EncodableValue(name));
            const bool* value = found == values->end()
                                    ? nullptr
                                    : std::get_if<bool>(&found->second);
            return value != nullptr && *value;
          };
          result->Success(flutter::EncodableValue(
              SetMaterial(flag("enabled"), flag("dark"))));
          return;
        }
        if (call.method_name() == "prepareUpdateDirectory") {
          const auto* path = std::get_if<std::string>(call.arguments());
          result->Success(flutter::EncodableValue(
              path != nullptr &&
              PrepareUpdateDirectory(Utf16FromUtf8(*path))));
          return;
        }
        if (call.method_name() != "dataDirectory") {
          result->NotImplemented();
          return;
        }
        result->Success(flutter::EncodableValue(flutter::EncodableMap{
            {flutter::EncodableValue("version"),
             flutter::EncodableValue(FLUTTER_VERSION)},
            {flutter::EncodableValue("path"),
             flutter::EncodableValue(Utf8FromUtf16(data_directory_.c_str()))},
            {flutter::EncodableValue("leaseHeld"), flutter::EncodableValue(true)},
            {flutter::EncodableValue("isolated"), flutter::EncodableValue(isolated_)},
        }));
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  runtime_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
