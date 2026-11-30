import runpy, gopt as G
try: runpy.run_path('r3b_qfx.py', run_name='__main__')
except BaseException as e: print('ERRO', repr(e), flush=True); G.open_term('clear')
