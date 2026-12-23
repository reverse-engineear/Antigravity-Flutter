#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

    // Frameless window controls channel.
    window_channel_ =
            std::make_unique < flutter::MethodChannel < flutter::EncodableValue >> (
                    flutter_controller_->engine()->messenger(), "antigravity/window",
                            &flutter::StandardMethodCodec::GetInstance());
    window_channel_->SetMethodCallHandler(
            [this](const flutter::MethodCall <flutter::EncodableValue> &call,
                   std::unique_ptr <flutter::MethodResult<flutter::EncodableValue>>
                   result) {
                HWND hwnd = GetHandle();
                if (!hwnd) {
                    result->Error("no_window", "The window is not available.");
                    return;
                }
                const std::string &method = call.method_name();
                if (method == "minimize") {
                    ShowWindow(hwnd, SW_MINIMIZE);
                    result->Success();
                } else if (method == "toggleMaximize") {
                    ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
                    result->Success(
                            flutter::EncodableValue(IsZoomed(hwnd) != 0));
                } else if (method == "close") {
                    PostMessage(hwnd, WM_CLOSE, 0, 0);
                    result->Success();
                } else if (method == "startDrag") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
                    result->Success();
                } else if (method == "resize_left") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTLEFT, 0);
                    result->Success();
                } else if (method == "resize_right") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTRIGHT, 0);
                    result->Success();
                } else if (method == "resize_top") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTTOP, 0);
                    result->Success();
                } else if (method == "resize_bottom") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTBOTTOM, 0);
                    result->Success();
                } else if (method == "resize_topLeft") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTTOPLEFT, 0);
                    result->Success();
                } else if (method == "resize_topRight") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTTOPRIGHT, 0);
                    result->Success();
                } else if (method == "resize_bottomLeft") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTBOTTOMLEFT, 0);
                    result->Success();
                } else if (method == "resize_bottomRight") {
                    ReleaseCapture();
                    SendMessage(hwnd, WM_NCLBUTTONDOWN, HTBOTTOMRIGHT, 0);
                    result->Success();
                } else if (method == "isMaximized") {
                    result->Success(
                            flutter::EncodableValue(IsZoomed(hwnd) != 0));
                } else {
                    result->NotImplemented();
                }
            });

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
    if (window_channel_) {
        window_channel_->SetMethodCallHandler(nullptr);
        window_channel_ = nullptr;
    }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
// Frameless-window geometry must be answered by Win32Window before the
// Flutter view handles the message: FlutterViewController intercepts
// WM_NCCALCSIZE/WM_GETMINMAXINFO and would restore the native caption.
if (message == WM_NCCALCSIZE || message == WM_GETMINMAXINFO) {
return
Win32Window::MessageHandler(hwnd, message, wparam, lparam
);
}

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

LRESULT result = Win32Window::MessageHandler(hwnd, message, wparam, lparam);
if (message ==
WM_SIZE &&window_channel_
) {
window_channel_->InvokeMethod(
"maximizedChanged",
std::make_unique<flutter::EncodableValue>(IsZoomed(hwnd)
!= 0));
}
return
result;
}
