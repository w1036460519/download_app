#include "flutter_window.h"

#include "utils.h"

#include <dxgi.h>
#include <wrl/client.h>

#include <optional>
#include <sstream>
#include <string_view>

#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <shellapi.h>
#include <shobjidl_core.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.System.h>
#include <winrt/Windows.Storage.h>
#include <winrt/Windows.Storage.AccessCache.h>
#include <winrt/Windows.Storage.Pickers.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
using Value = flutter::EncodableValue;
using Reply = flutter::MethodResult<Value>;
using winrt::Windows::Storage::AccessCache::StorageApplicationPermissions;

constexpr std::string_view kDirectPathPrefix = "path:";

// Query the adapter of Flutter's existing D3D device. Creating a separate
// device or enumerating adapter zero can report a different GPU.
std::string GraphicsAdapterInfo(flutter::FlutterEngine* engine) {
  Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
  if (!engine->GetGraphicsAdapter(adapter.GetAddressOf()) || !adapter) {
    return "adapter=unknown software=unknown reason=no_flutter_adapter";
  }
  DXGI_ADAPTER_DESC desc{};
  if (FAILED(adapter->GetDesc(&desc))) {
    return "adapter=unknown software=unknown reason=get_desc_failed";
  }

  const char* software = "unknown";
  Microsoft::WRL::ComPtr<IDXGIAdapter1> adapter1;
  DXGI_ADAPTER_DESC1 desc1{};
  if (SUCCEEDED(adapter.As(&adapter1)) && SUCCEEDED(adapter1->GetDesc1(&desc1))) {
    software = (desc1.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) != 0 ? "true" : "false";
  }

  std::ostringstream info;
  info << "adapter=\"" << Utf8FromUtf16(desc.Description) << "\""
       << " software=" << software
       << " vendorId=0x" << std::hex << desc.VendorId
       << " deviceId=0x" << desc.DeviceId << std::dec
       << " dedicatedMiB=" << desc.DedicatedVideoMemory / (1024 * 1024)
       << " sharedMiB=" << desc.SharedSystemMemory / (1024 * 1024);
  return info.str();
}

// 包身份和 AppContainer 是两回事，以进程令牌为准。
bool IsAppContainer() {
  HANDLE token = nullptr;
  winrt::check_bool(OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token));
  const winrt::handle process_token{token};
  DWORD is_app_container = 0;
  DWORD bytes_returned = 0;
  winrt::check_bool(GetTokenInformation(
      process_token.get(), TokenIsAppContainer, &is_app_container,
      sizeof(is_app_container), &bytes_returned));
  return is_app_container != 0;
}

// 只调用回收操作，不让 Shell 在回收失败时改为永久删除。
winrt::fire_and_forget TrashItem(std::string path, bool check,
                                std::weak_ptr<bool> alive, std::unique_ptr<Reply> reply) {
  winrt::apartment_context ui;
  std::optional<bool> result;
  HRESULT error = S_OK;
  try {
    co_await winrt::resume_background();
    const auto name = winrt::to_hstring(path);
    if (check) {
      wchar_t volume[MAX_PATH]{};
      if (GetVolumePathNameW(name.c_str(), volume, MAX_PATH)) {
        SHQUERYRBINFO info{};
        info.cbSize = sizeof(info);
        const HRESULT hr = SHQueryRecycleBinW(volume, &info);
        if (SUCCEEDED(hr)) result = true;
        else if (hr == HRESULT_FROM_WIN32(ERROR_NOT_SUPPORTED) || hr == E_NOTIMPL)
          result = false;
      }
    } else {
      winrt::com_ptr<IShellItem> item, parent, bin, recycled;
      winrt::com_ptr<ITransferSource> source;
      winrt::check_hresult(SHCreateItemFromParsingName(name.c_str(), nullptr, IID_PPV_ARGS(item.put())));
      winrt::check_hresult(item->GetParent(parent.put()));
      winrt::check_hresult(parent->BindToHandler(nullptr, BHID_Transfer, IID_PPV_ARGS(source.put())));
      winrt::check_hresult(SHGetKnownFolderItem(FOLDERID_RecycleBinFolder, KF_FLAG_DEFAULT,
                                               nullptr, IID_PPV_ARGS(bin.put())));
      winrt::check_hresult(source->RecycleItem(item.get(), bin.get(), TSF_NORMAL, recycled.put()));
      result = recycled.get() != nullptr;
    }
  } catch (const winrt::hresult_error& e) {
    error = e.code();
  }
  co_await ui;
  if (alive.expired()) co_return;
  if (FAILED(error)) reply->Error("trash", std::to_string(error));
  else if (result.has_value()) reply->Success(Value(*result));
  else reply->Success();
}

// Network drives can be slow. Resume on the platform thread before replying.
winrt::fire_and_forget AvailableBytes(std::string path, std::weak_ptr<bool> alive,
                                     std::unique_ptr<Reply> reply) {
  winrt::apartment_context ui;
  ULARGE_INTEGER free_bytes{};
  bool ok = false;
  try {
    co_await winrt::resume_background();
    const auto directory = winrt::to_hstring(path);
    ok = GetDiskFreeSpaceExW(directory.c_str(), &free_bytes, nullptr, nullptr) != FALSE;
  } catch (const winrt::hresult_error&) {
    ok = false;
  }
  co_await ui;
  if (alive.expired()) co_return;
  if (ok) reply->Success(Value(static_cast<int64_t>(free_bytes.QuadPart)));
  else reply->Success();
}

winrt::fire_and_forget OpenPath(std::string path, bool is_folder,
                               std::weak_ptr<bool> alive, std::unique_ptr<Reply> reply) {
  winrt::apartment_context ui;
  bool opened = false;
  try {
    const auto location = winrt::to_hstring(path);
    if (is_folder) {
      const auto folder = co_await winrt::Windows::Storage::StorageFolder::GetFolderFromPathAsync(location);
      opened = co_await winrt::Windows::System::Launcher::LaunchFolderAsync(folder);
    } else {
      const auto file = co_await winrt::Windows::Storage::StorageFile::GetFileFromPathAsync(location);
      opened = co_await winrt::Windows::System::Launcher::LaunchFileAsync(file);
    }
  } catch (const winrt::hresult_error&) {
    opened = false;
  }
  co_await ui;
  if (!alive.expired()) reply->Success(Value(opened));
}

winrt::fire_and_forget SelectFolder(HWND window, std::weak_ptr<bool> alive,
                                    std::unique_ptr<Reply> reply) {
  try {
    winrt::Windows::Storage::Pickers::FolderPicker picker;
    const auto owner = picker.try_as<IInitializeWithWindow>();
    if (owner) winrt::check_hresult(owner->Initialize(window));
    picker.FileTypeFilter().Append(L"*");
    const auto folder = co_await picker.PickSingleFolderAsync();
    if (alive.expired()) co_return;
    if (!folder) {
      reply->Success();
      co_return;
    }
    const auto path = folder.Path();
    if (path.empty()) {
      reply->Error("folder_access", "The folder has no native filesystem path.");
      co_return;
    }
    // Flutter 将 bookmark 当作不透明凭据，重启后交回 restoreFolder。
    const auto native_path = winrt::to_string(path);
    const auto locator = IsAppContainer()
        ? winrt::to_string(StorageApplicationPermissions::FutureAccessList().Add(folder))
        : std::string(kDirectPathPrefix) + native_path;
    reply->Success(Value(flutter::EncodableMap{
        {Value("path"), Value(native_path)},
        {Value("bookmark"), Value(locator)},
    }));
  } catch (const winrt::hresult_error& error) {
    if (!alive.expired()) reply->Error("folder_access", winrt::to_string(error.message()));
  }
}

winrt::fire_and_forget RestoreFolder(std::string token, std::weak_ptr<bool> alive,
                                     std::unique_ptr<Reply> reply) {
  try {
    // 普通桌面版保存的路径不包含 AppContainer 的目录授权。
    if (token.compare(0, kDirectPathPrefix.size(), kDirectPathPrefix) == 0) {
      if (IsAppContainer()) {
        reply->Success();
      } else {
        reply->Success(Value(token.substr(kDirectPathPrefix.size())));
      }
      co_return;
    }
    const auto list = StorageApplicationPermissions::FutureAccessList();
    const auto id = winrt::to_hstring(token);
    if (!list.ContainsItem(id)) {
      reply->Success();
      co_return;
    }
    const auto folder = co_await list.GetFolderAsync(id);
    if (!alive.expired()) reply->Success(Value(winrt::to_string(folder.Path())));
  } catch (const winrt::hresult_error& error) {
    if (!alive.expired()) reply->Error("folder_access", winrt::to_string(error.message()));
  }
}
}  // namespace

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
  graphics_channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "leopard/graphics",
      &flutter::StandardMethodCodec::GetInstance());
  graphics_channel_->SetMethodCallHandler(
      [this](const auto& call, std::unique_ptr<Reply> reply) {
        if (call.method_name() == "adapterInfo") {
          reply->Success(Value(GraphicsAdapterInfo(flutter_controller_->engine())));
        } else {
          reply->NotImplemented();
        }
      });
  storage_lifetime_ = std::make_shared<bool>(true);
  disk_channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "leopard/disk_space",
      &flutter::StandardMethodCodec::GetInstance());
  disk_channel_->SetMethodCallHandler([this](const auto& call, std::unique_ptr<Reply> reply) {
    const auto* path = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
    if (call.method_name() == "availableBytes" && path) {
      AvailableBytes(*path, storage_lifetime_, std::move(reply));
    } else {
      reply->NotImplemented();
    }
  });
  storage_channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "leopard/storage",
      &flutter::StandardMethodCodec::GetInstance());
  storage_channel_->SetMethodCallHandler([this](const auto& call, std::unique_ptr<Reply> reply) {
    if (call.method_name() == "canTrash" || call.method_name() == "moveToTrash") {
      const auto* path = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
      if (path) TrashItem(*path, call.method_name() == "canTrash", storage_lifetime_, std::move(reply));
      else reply->Error("trash", "Invalid path.");
    } else if (call.method_name() == "selectFolder") {
      SelectFolder(GetHandle(), storage_lifetime_, std::move(reply));
    } else if (call.method_name() == "openFolder" || call.method_name() == "openFile") {
      const auto* path = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
      if (path) OpenPath(*path, call.method_name() == "openFolder", storage_lifetime_, std::move(reply));
      else reply->Success(Value(false));
    } else if (call.method_name() == "restoreFolder") {
      const auto* token = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
      if (token) RestoreFolder(*token, storage_lifetime_, std::move(reply));
      else reply->Error("folder_access", "Invalid folder token.");
    } else if (call.method_name() == "localFolder") {
      try {
        const auto folder = winrt::Windows::Storage::ApplicationData::Current().LocalFolder();
        reply->Success(Value(winrt::to_string(folder.Path())));
      } catch (const winrt::hresult_error& error) {
        reply->Error("folder_access", winrt::to_string(error.message()));
      }
    } else {
      reply->NotImplemented();
    }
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
  storage_lifetime_.reset();
  if (graphics_channel_) graphics_channel_->SetMethodCallHandler(nullptr);
  graphics_channel_.reset();
  if (disk_channel_) disk_channel_->SetMethodCallHandler(nullptr);
  disk_channel_.reset();
  if (storage_channel_) storage_channel_->SetMethodCallHandler(nullptr);
  storage_channel_.reset();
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
