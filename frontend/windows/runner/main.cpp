#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

struct ScopedHandle {
  HANDLE handle = nullptr;
  explicit ScopedHandle(HANDLE h) : handle(h) {}
  ~ScopedHandle() {
    if (handle != nullptr) {
      ::CloseHandle(handle);
    }
  }
  // Releases handle ownership without closing (used for self-assigned Job
  // Objects so the OS kernel closes the handle atomically on process exit/crash
  // instead of terminating CarviGym.exe mid-teardown).
  HANDLE release() {
    HANDLE released = handle;
    handle = nullptr;
    return released;
  }
  ScopedHandle(const ScopedHandle&) = delete;
  ScopedHandle& operator=(const ScopedHandle&) = delete;
};

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Enforce a single CarviGym desktop instance and bring the running window to
  // the foreground if the user launches the app a second time.
  ScopedHandle single_instance_mutex(
      ::CreateMutexW(nullptr, TRUE, L"Local\\CarviGym_SingleInstance"));
  if (single_instance_mutex.handle != nullptr &&
      ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"CarviGym");
    if (existing != nullptr) {
      if (::IsIconic(existing)) {
        ::ShowWindow(existing, SW_RESTORE);
      } else {
        ::ShowWindow(existing, SW_SHOW);
      }
      ::SetForegroundWindow(existing);
    }
    return EXIT_SUCCESS;
  }

  // Bind this process and all spawned children (including the bundled javaw.exe
  // backend) to a Win32 Job Object so crashes or Task Manager termination never
  // leave orphaned server processes behind.
  ScopedHandle job_object(::CreateJobObjectW(nullptr, nullptr));
  if (job_object.handle != nullptr) {
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION job_info = {};
    job_info.BasicLimitInformation.LimitFlags =
        JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (::SetInformationJobObject(
            job_object.handle, JobObjectExtendedLimitInformation, &job_info,
            sizeof(job_info)) &&
        ::AssignProcessToJobObject(job_object.handle, ::GetCurrentProcess())) {
      // Hand lifetime to the OS kernel: closing this handle inside wWinMain
      // would hard-terminate CarviGym.exe before CRT teardown or EXIT_FAILURE.
      job_object.release();
    }
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  // Origin (0, 0) centers the desktop window on the active monitor and clamps
  // cleanly to its work area so smaller laptops (e.g. 1366x768) never overflow.
  Win32Window::Point origin(0, 0);
  Win32Window::Size size(1280, 820);
  if (!window.Create(L"CarviGym", origin, size)) {
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
