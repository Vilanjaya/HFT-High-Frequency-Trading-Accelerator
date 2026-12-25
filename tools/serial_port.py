"""A small serial port for Windows, so that nothing has to be installed."""
import ctypes
from ctypes import wintypes

kernel = ctypes.WinDLL("kernel32", use_last_error=True)
kernel.CreateFileW.restype = wintypes.HANDLE
kernel.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p,
                               wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
for name in ("SetupComm", "PurgeComm", "SetCommState", "GetCommState", "SetCommTimeouts",
             "ReadFile", "WriteFile", "CloseHandle"):
    getattr(kernel, name).restype = wintypes.BOOL


class Settings(ctypes.Structure):       # called DCB in the Windows documentation
    _fields_ = [("size", wintypes.DWORD), ("baud", wintypes.DWORD), ("flags", wintypes.DWORD),
                ("reserved", wintypes.WORD), ("xon_limit", wintypes.WORD), ("xoff_limit", wintypes.WORD),
                ("bits", ctypes.c_ubyte), ("parity", ctypes.c_ubyte), ("stop", ctypes.c_ubyte),
                ("characters", ctypes.c_char * 5), ("reserved2", wintypes.WORD)]


class SerialPort:
    def __init__(self, name, baud, timeout=2.0):
        read_and_write, open_existing = 0xC0000000, 3
        handle = kernel.CreateFileW(rf"\\.\{name}", read_and_write, 0, None, open_existing, 0, None)
        if handle == wintypes.HANDLE(-1).value:
            raise OSError(f"cannot open {name}: {ctypes.FormatError(ctypes.get_last_error()).strip()}")
        self.handle = wintypes.HANDLE(handle)
        settings = Settings(size=ctypes.sizeof(Settings))
        self.check(kernel.GetCommState(self.handle, ctypes.byref(settings)))
        settings.baud, settings.flags = baud, 1         # binary, no flow control
        settings.bits, settings.parity, settings.stop = 8, 0, 0
        self.check(kernel.SetCommState(self.handle, ctypes.byref(settings)))
        self.check(kernel.SetupComm(self.handle, 1 << 16, 1 << 16))
        # A read returns what has arrived, and waits for the first byte only
        limits = (wintypes.DWORD * 5)(0xFFFFFFFF, 0xFFFFFFFF, int(timeout * 1000), 0, 5000)
        self.check(kernel.SetCommTimeouts(self.handle, limits))
        self.waiting = b""

    @staticmethod
    def check(worked):
        if not worked:
            raise ctypes.WinError(ctypes.get_last_error())

    def discard(self):
        self.check(kernel.PurgeComm(self.handle, 0xF))
        self.waiting = b""

    def write(self, data):
        done = wintypes.DWORD()
        self.check(kernel.WriteFile(self.handle, data, len(data), ctypes.byref(done), None))
        if done.value != len(data):
            raise TimeoutError("the board is not accepting data")

    def read(self, count):
        while len(self.waiting) < count:
            piece, done = ctypes.create_string_buffer(65536), wintypes.DWORD()
            self.check(kernel.ReadFile(self.handle, piece, len(piece), ctypes.byref(done), None))
            if not done.value:
                raise TimeoutError("the board did not answer")
            self.waiting += piece.raw[:done.value]
        data, self.waiting = self.waiting[:count], self.waiting[count:]
        return data

    def close(self):
        kernel.CloseHandle(self.handle)
