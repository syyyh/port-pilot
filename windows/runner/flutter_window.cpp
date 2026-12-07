#include "flutter_window.h"

#include <optional>
#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr DWORD kBorderColorAttribute = 34;
constexpr DWORD kCaptionColorAttribute = 35;
constexpr DWORD kTextColorAttribute = 36;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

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
  theme_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "port_pilot/window_theme",
      &flutter::StandardMethodCodec::GetInstance());
  theme_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "apply") {
          result->NotImplemented();
          return;
        }
        const auto* arguments = call.arguments()
            ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
        auto read_color = [arguments](const char* key, COLORREF& color) {
          if (!arguments) return false;
          const auto entry = arguments->find(flutter::EncodableValue(key));
          if (entry == arguments->end()) return false;
          int64_t value = -1;
          if (const auto* value32 = std::get_if<int32_t>(&entry->second)) {
            value = *value32;
          } else if (const auto* value64 = std::get_if<int64_t>(&entry->second)) {
            value = *value64;
          }
          if (value < 0 || value > 0xFFFFFFFFLL) return false;
          color = RGB((value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF);
          return true;
        };
        COLORREF background = 0;
        COLORREF foreground = 0;
        const bool* dark = nullptr;
        if (arguments) {
          const auto entry = arguments->find(flutter::EncodableValue("dark"));
          if (entry != arguments->end()) dark = std::get_if<bool>(&entry->second);
        }
        if (!read_color("background", background) ||
            !read_color("foreground", foreground) || !dark) {
          result->Error("invalid_theme", "Invalid window theme colors.");
          return;
        }
        frame_background_ = background;
        frame_foreground_ = foreground;
        frame_dark_ = *dark ? TRUE : FALSE;
        has_frame_theme_ = true;
        result->Success(flutter::EncodableValue(ApplyFrameTheme()));
      });
  scan_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "port_pilot/scan_process",
      &flutter::StandardMethodCodec::GetInstance());
  scan_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "guard" && call.method_name() != "release") {
          result->NotImplemented();
          return;
        }
        const auto* argument = call.arguments();
        int64_t process_id = 0;
        if (argument) {
          if (const auto* value32 = std::get_if<int32_t>(argument)) {
            process_id = *value32;
          } else if (const auto* value64 = std::get_if<int64_t>(argument)) {
            process_id = *value64;
          }
        }
        if (process_id <= 0 || process_id > MAXDWORD) {
          result->Error("invalid_pid", "Invalid scan process ID.");
          return;
        }
        const auto pid = static_cast<DWORD>(process_id);
        const auto existing = scan_jobs_.find(pid);
        if (call.method_name() == "release") {
          if (existing != scan_jobs_.end()) {
            CloseHandle(existing->second);
            scan_jobs_.erase(existing);
          }
          result->Success();
          return;
        }
        if (existing != scan_jobs_.end()) {
          result->Success();
          return;
        }
        HANDLE process = OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE,
                                     FALSE, pid);
        HANDLE job = CreateJobObject(nullptr, nullptr);
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        const bool guarded = process && job &&
            SetInformationJobObject(job, JobObjectExtendedLimitInformation,
                                    &limits, sizeof(limits)) &&
            AssignProcessToJobObject(job, process);
        const DWORD error = guarded ? ERROR_SUCCESS : GetLastError();
        if (process) CloseHandle(process);
        if (!guarded) {
          if (job) CloseHandle(job);
          result->Error("scan_guard_failed",
                        "Cannot protect scan process: " + std::to_string(error));
          return;
        }
        scan_jobs_[pid] = job;
        result->Success();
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
  for (const auto& entry : scan_jobs_) CloseHandle(entry.second);
  scan_jobs_.clear();
  scan_channel_ = nullptr;
  theme_channel_ = nullptr;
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
    case WM_THEMECHANGED:
    case WM_SETTINGCHANGE:
    case WM_DWMCOLORIZATIONCOLORCHANGED:
      if (has_frame_theme_) {
        ApplyFrameTheme();
        return 0;
      }
      break;
    case WM_GETMINMAXINFO: {
      const UINT dpi = GetDpiForWindow(hwnd);
      RECT minimum = {0, 0, MulDiv(980, dpi, 96), MulDiv(680, dpi, 96)};
      AdjustWindowRectExForDpi(&minimum,
                              static_cast<DWORD>(GetWindowLongPtr(hwnd, GWL_STYLE)),
                              FALSE,
                              static_cast<DWORD>(GetWindowLongPtr(hwnd, GWL_EXSTYLE)),
                              dpi);
      auto* limits = reinterpret_cast<MINMAXINFO*>(lparam);
      limits->ptMinTrackSize.x = minimum.right - minimum.left;
      limits->ptMinTrackSize.y = minimum.bottom - minimum.top;
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

flutter::EncodableMap FlutterWindow::ApplyFrameTheme() {
  flutter::EncodableMap result;
  const HWND window = GetHandle();
  if (!window || !has_frame_theme_) return result;
  HRESULT dark_result = DwmSetWindowAttribute(window, 20, &frame_dark_, sizeof(frame_dark_));
  if (FAILED(dark_result)) {
    dark_result = DwmSetWindowAttribute(window, 19, &frame_dark_, sizeof(frame_dark_));
  }
  DwmSetWindowAttribute(window, kBorderColorAttribute, &frame_background_, sizeof(frame_background_));
  const HRESULT caption_result = DwmSetWindowAttribute(window, kCaptionColorAttribute, &frame_background_, sizeof(frame_background_));
  const HRESULT text_result = DwmSetWindowAttribute(window, kTextColorAttribute, &frame_foreground_, sizeof(frame_foreground_));
  RedrawWindow(window, nullptr, nullptr, RDW_INVALIDATE | RDW_FRAME);
  result[flutter::EncodableValue("captionApplied")] = flutter::EncodableValue(SUCCEEDED(caption_result));
  result[flutter::EncodableValue("textApplied")] = flutter::EncodableValue(SUCCEEDED(text_result));
  result[flutter::EncodableValue("darkApplied")] = flutter::EncodableValue(SUCCEEDED(dark_result));
  return result;
}
