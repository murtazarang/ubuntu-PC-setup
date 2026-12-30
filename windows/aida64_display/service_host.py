"""Entry point of AX206Panel.exe.

Without arguments Windows runs it as the AX206Panel service; with a command it
is a diagnostic tool. Installed layout, writable by administrators only:

    AX206Panel\\bin\\AX206Panel.exe, bin\\lib\\LibreHardwareMonitorLib.dll
    AX206Panel\\portrait.yaml, service.json   (yours; kept by upgrades)
    AX206Panel\\logs\\service.log
"""
import argparse
import json
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import sys

from lifecycle import DisplayState, SingleInstance

BIN = Path(sys.executable).resolve().parent
APP = BIN.parent


class ServiceLifecycle:
    """Pure control mapping, also exercised by tests without installing a service."""
    def __init__(self, state):
        self.state = state

    def stop(self):
        self.state.darken(shutdown=True)

    def power(self, event):
        if event == 4:  # PBT_APMSUSPEND
            self.state.darken()
        elif event in (7, 18):  # PBT_APMRESUMESUSPEND / RESUMEAUTOMATIC
            self.state.resume()
        return 0  # NO_ERROR from HandlerEx


def service_backend():
    """Never search per-user/vcpkg/Chocolatey DLL locations as LocalSystem."""
    import ctypes
    from ctypes import wintypes
    import importlib
    get_dir = ctypes.windll.kernel32.GetSystemDirectoryW
    get_dir.argtypes = [wintypes.LPWSTR, wintypes.UINT]
    get_dir.restype = wintypes.UINT
    buffer = ctypes.create_unicode_buffer(32768)
    length = get_dir(buffer, len(buffer))
    if not length or length >= len(buffer):
        raise RuntimeError('Cannot resolve the protected Windows system directory')
    return load_system_backend(Path(buffer.value), importlib.import_module)


def load_system_backend(system, loader):
    for module, name in [('libusb0','libusb0.dll'), ('libusb1','libusb-1.0.dll')]:
        dll = system / name
        if dll.is_file():
            try:
                backend = loader('usb.backend.' + module).get_backend(find_library=lambda _: str(dll))
                if backend is not None:
                    return backend, module
            except Exception:
                logging.exception('Could not load protected USB backend %s', dll)
    raise RuntimeError('No usable libusb0.dll or libusb-1.0.dll in Windows System32. '
                       'Service does not load USB libraries from user-writable folders. '
                       'The existing USB driver was not changed.')


def make_service(service_module, framework):
    class AX206Service(framework):
        _svc_name_ = 'AX206Panel'
        _svc_display_name_ = 'AX206 Display Panel'
        _svc_description_ = 'Portrait AX206 hardware monitor managed by ubuntu-PC-setup.'

        def __init__(self, args):
            super().__init__(args)
            self.state = DisplayState()
            self.lifecycle = ServiceLifecycle(self.state)

        def GetAcceptedControls(self):
            return super().GetAcceptedControls() | service_module.SERVICE_ACCEPT_POWEREVENT

        def SvcStop(self):
            self.ReportServiceStatus(service_module.SERVICE_STOP_PENDING)
            self.lifecycle.stop()

        def SvcShutdown(self):
            self.SvcStop()

        def SvcOtherEx(self, control, event_type, data):
            if control == service_module.SERVICE_CONTROL_POWEREVENT:
                return self.lifecycle.power(event_type)
            return super().SvcOtherEx(control, event_type, data)

        def SvcDoRun(self):
            log_dir = APP / 'logs'
            log_dir.mkdir(exist_ok=True)
            handler = RotatingFileHandler(log_dir / 'service.log', maxBytes=2_000_000,
                                          backupCount=2, encoding='utf-8')
            logging.basicConfig(level=logging.INFO, handlers=[handler], force=True)
            logging.info('AX206 Windows service starting')
            try:
                from panel import main
                from safe_theme import validate_theme
                theme = APP / 'portrait.yaml'
                validate_theme(theme)
                rotation = json.loads((APP / 'service.json').read_text(encoding='utf-8-sig'))['rotation']
                if type(rotation) is not int or rotation not in (0, 90, 180, 270):
                    raise ValueError('rotation in service.json must be 0, 90, 180 or 270')
                main(['--rotation', str(rotation)], state=self.state,
                     backend_provider=service_backend, theme=theme)
                if not self.state.stopped.is_set():
                    raise RuntimeError('Panel loop exited without a stop request')
            except Exception:
                logging.exception('AX206 Windows service failed')
                raise  # SCM host reports failure; configured recovery restarts it.
            finally:
                handler.flush()
                handler.close()
    return AX206Service


def dispatch():
    import pywintypes
    import servicemanager
    import win32service
    import win32serviceutil
    service = make_service(win32service, win32serviceutil.ServiceFramework)
    servicemanager.Initialize()
    servicemanager.PrepareToHostSingle(service)
    try:
        servicemanager.StartServiceCtrlDispatcher()
    except pywintypes.error as error:
        if error.winerror != 1063:  # not started by Windows' service manager
            raise
        sys.exit('AX206Panel runs as a Windows service. To install it, run AX206Panel-Setup.exe. '
                 'For diagnostics, run AX206Panel.exe --help.')


def main():
    os.environ['AX206_LHM_DLL'] = str(BIN / 'lib' / 'LibreHardwareMonitorLib.dll')
    if len(sys.argv) == 1:
        return dispatch()
    parser = argparse.ArgumentParser(prog='AX206Panel')
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('info', help='show the display size (stop the service first)')
    commands.add_parser('test-pattern', help='show colour bars (stop the service first)')
    commands.add_parser('sensors', help='list every hardware sensor (run as administrator)')
    commands.add_parser('preview', help='draw the theme with sample values, without a display').add_argument('file')
    args = parser.parse_args()
    if args.command == 'preview':
        from panel import main as panel
        from safe_theme import validate_theme
        validate_theme(APP / 'portrait.yaml')
        return panel(['--preview', args.file], theme=APP / 'portrait.yaml')
    from ax206panel.__main__ import main as upstream
    if args.command == 'sensors':
        return upstream(['--list-sensors'])
    with SingleInstance():  # the display accepts one program at a time
        return upstream(['--' + args.command])


if __name__ == '__main__':
    sys.exit(main())
