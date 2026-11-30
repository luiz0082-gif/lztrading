s = open('vp_batch.py', encoding='utf-8').read()
hider = r'''
def _hider():
    """Esconde continuamente janelas dos terminais/agentes dos harnesses (C:\ClearMM_*), nunca dos terminais do usuario."""
    import ctypes
    from ctypes import wintypes
    u, k = ctypes.windll.user32, ctypes.windll.kernel32
    cache = {}
    def owned(pid):
        if pid in cache: return cache[pid]
        h = k.OpenProcess(0x1000, False, pid); ok = False
        if h:
            buf = ctypes.create_unicode_buffer(520); n = wintypes.DWORD(520)
            if k.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n)): ok = buf.value.lower().startswith('c:\\clearmm_')
            k.CloseHandle(h)
        cache[pid] = ok; return ok
    CB = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def cb(hwnd, _):
        pid = wintypes.DWORD(); u.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if u.IsWindowVisible(hwnd) and owned(pid.value): u.ShowWindow(hwnd, 0)
        return True
    f = CB(cb)
    while True:
        u.EnumWindows(f, 0); time.sleep(0.15)

'''
if '_hider' not in s:
    s = s.replace('def worker(', hider + 'def worker(', 1)
    s = s.replace('    q = queue.Queue(); [q.put(j) for j in jobs]', '    threading.Thread(target=_hider, daemon=True).start()\n    q = queue.Queue(); [q.put(j) for j in jobs]', 1)
    open('vp_batch.py', 'w', encoding='utf-8').write(s)
import ast; ast.parse(open('vp_batch.py', encoding='utf-8').read()); print('ok', '_hider' in open('vp_batch.py', encoding='utf-8').read())
