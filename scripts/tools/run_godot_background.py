"""Render Godot on a private Windows desktop, without touching the input desktop.

Usage: python scripts/tools/run_godot_background.py --godot <exe> --log <file>
       -- <Godot arguments, including --path and capture scene>
The scene reads its real GPU viewport. This tool never calls SwitchDesktop.
"""
import argparse
import ctypes
from ctypes import wintypes
import json
import msvcrt
import os
from pathlib import Path
import subprocess
import sys
import time


CREATE_SUSPENDED = 0x00000004
CREATE_NO_WINDOW = 0x08000000
JOB_OBJECT_EXTENDED_LIMIT_INFORMATION = 9
JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000


class BasicJobLimits(ctypes.Structure):
    _fields_ = [('process_time_limit', ctypes.c_longlong), ('job_time_limit', ctypes.c_longlong),
                ('flags', wintypes.DWORD), ('min_working_set', ctypes.c_size_t),
                ('max_working_set', ctypes.c_size_t), ('active_process_limit', wintypes.DWORD),
                ('affinity', ctypes.c_size_t), ('priority_class', wintypes.DWORD),
                ('scheduling_class', wintypes.DWORD)]


class ExtendedJobLimits(ctypes.Structure):
    _fields_ = [('basic', BasicJobLimits), ('io_counters', ctypes.c_ulonglong * 6),
                ('process_memory_limit', ctypes.c_size_t), ('job_memory_limit', ctypes.c_size_t),
                ('peak_process_memory', ctypes.c_size_t), ('peak_job_memory', ctypes.c_size_t)]


def create_capture_job(kernel):
    kernel.CreateJobObjectW.argtypes = [ctypes.c_void_p, wintypes.LPCWSTR]
    kernel.CreateJobObjectW.restype = wintypes.HANDLE
    kernel.SetInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]
    kernel.SetInformationJobObject.restype = wintypes.BOOL
    kernel.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
    kernel.AssignProcessToJobObject.restype = wintypes.BOOL
    kernel.ResumeThread.argtypes = [wintypes.HANDLE]
    kernel.ResumeThread.restype = wintypes.DWORD
    job = kernel.CreateJobObjectW(None, None)
    if not job:
        raise ctypes.WinError(ctypes.get_last_error())
    limits = ExtendedJobLimits()
    limits.basic.flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    if not kernel.SetInformationJobObject(job, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION,
                                          ctypes.byref(limits), ctypes.sizeof(limits)):
        error = ctypes.get_last_error()
        kernel.CloseHandle(job)
        raise ctypes.WinError(error)
    return job


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot', required=True, type=Path)
    parser.add_argument('--log', required=True, type=Path)
    parser.add_argument('--timeout', type=float, default=240)
    parser.add_argument('--cpu-samples', action='store_true', help='record primary-thread and process CPU time')
    parser.add_argument('--wait-samples', action='store_true', help='sample the primary thread wait chain and CPU cycles')
    parser.add_argument('args', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if sys.platform != 'win32':
        parser.error('private desktops are Windows-only')
    if not args.godot.is_file():
        parser.error('Godot executable does not exist')
    godot = args.godot.resolve()
    # Official _console.exe is a launcher: monitor/terminate the engine itself.
    if godot.name.lower().endswith('_console.exe'):
        engine = godot.with_name(godot.name[:-len('_console.exe')] + '.exe')
        if not engine.is_file():
            parser.error('pass the engine executable, not a console launcher')
        godot = engine
    child_args = args.args[1:] if args.args[:1] == ['--'] else args.args
    if '--headless' in child_args or '--always-on-top' in child_args:
        parser.error('use ordinary headless execution or omit --always-on-top')
    if '--' not in child_args:
        child_args.append('--')
    child_args.append('--background-capture')

    user = ctypes.WinDLL('user32', use_last_error=True)
    user.CreateDesktopW.argtypes = [wintypes.LPCWSTR, wintypes.LPCWSTR, ctypes.c_void_p,
                                   wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p]
    user.CreateDesktopW.restype = wintypes.HANDLE
    user.CloseDesktop.argtypes = [wintypes.HANDLE]
    user.GetForegroundWindow.restype = wintypes.HWND
    user.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
    enum_proc = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    user.EnumDesktopWindows.argtypes = [wintypes.HANDLE, enum_proc, wintypes.LPARAM]
    user.GetUserObjectInformationW.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p,
                                             wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]

    def desktop_name(handle):
        buffer = ctypes.create_unicode_buffer(256)
        needed = wintypes.DWORD()
        if not user.GetUserObjectInformationW(handle, 2, buffer, ctypes.sizeof(buffer), ctypes.byref(needed)):
            return ''
        return buffer.value

    class StartupInfo(ctypes.Structure):
        _fields_ = [('cb', wintypes.DWORD), ('reserved', wintypes.LPWSTR), ('desktop', wintypes.LPWSTR),
                    ('title', wintypes.LPWSTR), ('x', wintypes.DWORD), ('y', wintypes.DWORD),
                    ('width', wintypes.DWORD), ('height', wintypes.DWORD), ('xchars', wintypes.DWORD),
                    ('ychars', wintypes.DWORD), ('fill', wintypes.DWORD), ('flags', wintypes.DWORD),
                    ('show', wintypes.WORD), ('reserved_size', wintypes.WORD), ('reserved_ptr', ctypes.c_void_p),
                    ('stdin', wintypes.HANDLE), ('stdout', wintypes.HANDLE), ('stderr', wintypes.HANDLE)]

    class ProcessInfo(ctypes.Structure):
        _fields_ = [('process', wintypes.HANDLE), ('thread', wintypes.HANDLE),
                    ('pid', wintypes.DWORD), ('tid', wintypes.DWORD)]

    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.CreateProcessW.argtypes = [wintypes.LPCWSTR, wintypes.LPWSTR, ctypes.c_void_p, ctypes.c_void_p,
                                     wintypes.BOOL, wintypes.DWORD, ctypes.c_void_p, wintypes.LPCWSTR,
                                     ctypes.POINTER(StartupInfo), ctypes.POINTER(ProcessInfo)]
    kernel.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    kernel.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
    kernel.TerminateProcess.argtypes = [wintypes.HANDLE, wintypes.UINT]
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    if args.cpu_samples or args.wait_samples:
        time_args = [wintypes.HANDLE] + [ctypes.POINTER(wintypes.FILETIME)] * 4
        for timer in (kernel.GetThreadTimes, kernel.GetProcessTimes):
            timer.argtypes = time_args
            timer.restype = wintypes.BOOL
        cpu_times = [wintypes.FILETIME() for _ in range(4)]
        cpu_series = []
    name = f'CodexGodotCapture_{time.time_ns()}'
    desktop = user.CreateDesktopW(name, None, None, 0, 0x01FF, None)
    if not desktop:
        raise ctypes.WinError(ctypes.get_last_error())
    # Only the child runs on this desktop. This process stays on the user's
    # desktop to monitor the actual interactive foreground window.
    # CPython's subprocess.STARTUPINFO ignores a dynamically assigned lpDesktop.
    # Call CreateProcessW with the real native structure instead.
    startup = StartupInfo()
    startup.cb = ctypes.sizeof(startup)
    startup.desktop = name
    startup.flags = 0x0101  # USESTDHANDLES | USESHOWWINDOW
    startup.show = 0
    foreground_samples = 0
    wait_sampler = None
    samples = 0
    process = ProcessInfo()
    job = None
    started = time.monotonic()
    try:
        job = create_capture_job(kernel)
        args.log.parent.mkdir(parents=True, exist_ok=True)
        with args.log.open('w', encoding='utf-8') as output, open(os.devnull, 'r') as empty:
            startup.stdin = msvcrt.get_osfhandle(empty.fileno())
            startup.stdout = startup.stderr = msvcrt.get_osfhandle(output.fileno())
            os.set_handle_inheritable(startup.stdin, True)
            os.set_handle_inheritable(startup.stdout, True)
            command = ctypes.create_unicode_buffer(subprocess.list2cmdline([str(godot), '--windowed', *child_args]))
            if not kernel.CreateProcessW(str(godot), command, None, None, True, CREATE_NO_WINDOW | CREATE_SUSPENDED,
                                         None, str(Path.cwd()), ctypes.byref(startup), ctypes.byref(process)):
                raise ctypes.WinError(ctypes.get_last_error())
            if not kernel.AssignProcessToJobObject(job, process.process) or kernel.ResumeThread(process.thread) == 0xFFFFFFFF:
                raise ctypes.WinError(ctypes.get_last_error())
            private_windows = []

            @enum_proc
            def find_engine_window(hwnd, _param):
                owner = wintypes.DWORD()
                user.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
                if owner.value == process.pid:
                    private_windows.append(hwnd)
                return True

            # Verify real engine windows on the private desktop. Godot creates
            # its GUI on another thread, so the primary thread is insufficient.
            deadline = time.monotonic() + 5
            while not private_windows and time.monotonic() < deadline and kernel.WaitForSingleObject(process.process, 0) == 0x0102:
                user.EnumDesktopWindows(desktop, find_engine_window, 0)
                time.sleep(0.01)
            actual_desktop = desktop_name(desktop) if private_windows else ''
            if actual_desktop != name:
                raise RuntimeError(f'No engine window on private desktop {name}')
            if args.wait_samples:
                wait_sampler = WaitSampler(kernel)
            while kernel.WaitForSingleObject(process.process, 0) == 0x0102:
                pid = wintypes.DWORD()
                user.GetWindowThreadProcessId(user.GetForegroundWindow(), ctypes.byref(pid))
                samples += 1
                if pid.value == process.pid:
                    foreground_samples += 1
                if args.cpu_samples or args.wait_samples:
                    before = time.time_ns()
                    primary_cpu = read_cpu_time(kernel.GetThreadTimes, process.thread, cpu_times)
                    process_cpu = read_cpu_time(kernel.GetProcessTimes, process.process, cpu_times)
                    after = time.time_ns()
                    cpu_series.append([(before + after) // 2000, primary_cpu, process_cpu])
                    if wait_sampler is not None:
                        wait_sampler.sample(process.thread, process.tid)
                if time.monotonic() - started > args.timeout:
                    raise TimeoutError('Godot capture exceeded timeout')
                time.sleep(0.008 if args.wait_samples else 0.02)
            exit_code = wintypes.DWORD()
            kernel.GetExitCodeProcess(process.process, ctypes.byref(exit_code))
            report = {'engine': str(godot), 'pid': process.pid, 'private_desktop': name, 'verified_desktop': actual_desktop,
                      'foreground_samples': foreground_samples, 'samples': samples,
                      'exit_code': exit_code.value, 'elapsed_seconds': time.monotonic() - started}
            if args.cpu_samples or args.wait_samples:
                args.log.with_suffix('.cpu.json').write_text(json.dumps({
                    'pid': process.pid, 'primary_tid': process.tid,
                    'columns': ['unix_usec', 'primary_thread_cpu_usec', 'process_cpu_usec'],
                    'samples': cpu_series,
                }), encoding='utf-8')
            if wait_sampler is not None:
                args.log.with_suffix('.wait.json').write_text(json.dumps({
                    'pid': process.pid, 'primary_tid': process.tid,
                    'columns': ['before_unix_usec', 'after_unix_usec', 'primary_cycles', 'cycle', 'error', 'nodes'],
                    'node_columns': ['type', 'status', 'pid_if_thread', 'tid_if_thread'],
                    'samples': wait_sampler.series,
                }), encoding='utf-8')
            args.log.with_suffix('.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
            print(f'GODOT_BACKGROUND exit={exit_code.value} foreground_samples={foreground_samples} '
                  f'samples={samples} desktop={name} engine={godot.name} log={args.log}')
            return exit_code.value if foreground_samples == 0 else 8
    finally:
        if wait_sampler is not None:
            wait_sampler.close()
        if process.process:
            if kernel.WaitForSingleObject(process.process, 0) == 0x0102:
                kernel.TerminateProcess(process.process, 1)
                kernel.WaitForSingleObject(process.process, 10000)
            kernel.CloseHandle(process.process)
            kernel.CloseHandle(process.thread)
        if job:
            kernel.CloseHandle(job)
        user.CloseDesktop(desktop)


def read_cpu_time(timer, handle, times):
    if not timer(handle, *times):
        return None
    return sum((value.dwHighDateTime << 32) + value.dwLowDateTime for value in times[2:]) // 10


class WaitThread(ctypes.Structure):
    _fields_ = [('pid', wintypes.DWORD), ('tid', wintypes.DWORD),
                ('wait_time', wintypes.DWORD), ('context_switches', wintypes.DWORD)]


class WaitLock(ctypes.Structure):
    _fields_ = [('name', wintypes.WCHAR * 128), ('timeout', ctypes.c_longlong), ('alertable', wintypes.BOOL)]


class WaitObject(ctypes.Union):
    _fields_ = [('thread', WaitThread), ('lock', WaitLock)]


class WaitNode(ctypes.Structure):
    _fields_ = [('type', ctypes.c_int), ('status', ctypes.c_int), ('object', WaitObject)]


class WaitSampler:
    def __init__(self, kernel):
        self.api = ctypes.WinDLL('advapi32', use_last_error=True)
        self.api.OpenThreadWaitChainSession.argtypes = [wintypes.DWORD, ctypes.c_void_p]
        self.api.OpenThreadWaitChainSession.restype = wintypes.HANDLE
        self.api.GetThreadWaitChain.argtypes = [wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD,
                                               ctypes.POINTER(wintypes.DWORD), ctypes.POINTER(WaitNode),
                                               ctypes.POINTER(wintypes.BOOL)]
        self.api.GetThreadWaitChain.restype = wintypes.BOOL
        self.api.CloseThreadWaitChainSession.argtypes = [wintypes.HANDLE]
        self.api.CloseThreadWaitChainSession.restype = None
        self.query_cycles = kernel.QueryThreadCycleTime
        self.query_cycles.argtypes = [wintypes.HANDLE, ctypes.POINTER(ctypes.c_ulonglong)]
        self.query_cycles.restype = wintypes.BOOL
        self.nodes = (WaitNode * 16)()
        self.count = wintypes.DWORD()
        self.cycle = wintypes.BOOL()
        self.cycles = ctypes.c_ulonglong()
        self.series = []
        self.session = self.api.OpenThreadWaitChainSession(0, None)
        if not self.session:
            raise ctypes.WinError(ctypes.get_last_error())

    def sample(self, handle, tid):
        before = time.time_ns() // 1000
        cycles = self.cycles.value if self.query_cycles(handle, ctypes.byref(self.cycles)) else None
        self.count.value = len(self.nodes)
        self.cycle.value = False
        ok = self.api.GetThreadWaitChain(self.session, None, 0, tid, ctypes.byref(self.count),
                                         self.nodes, ctypes.byref(self.cycle))
        error = 0 if ok else ctypes.get_last_error()
        after = time.time_ns() // 1000
        nodes = [[node.type, node.status, node.object.thread.pid, node.object.thread.tid]
                 if node.type == 8 else [node.type, node.status, None, None]
                 for node in self.nodes[:self.count.value]] if ok else []
        self.series.append([before, after, cycles, bool(self.cycle.value), error, nodes])

    def close(self):
        self.api.CloseThreadWaitChainSession(self.session)


if __name__ == '__main__':
    raise SystemExit(main())
