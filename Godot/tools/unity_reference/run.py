"""usage: run.py <exe> <out root> <timeout s> name:script:WxH [name:script:WxH ...]
Starts one build copy per argument without taking focus, waits, and stops only those processes."""
import os, subprocess, sys, time, secrets
exe, out, timeout = sys.argv[1], sys.argv[2], float(sys.argv[3])
ps = []; x = 0
for i, spec in enumerate(sys.argv[4:]):
    name, script, size = spec.split(':')
    w, h = size.split('x')
    d = os.path.join(out, name); os.makedirs(d, exist_ok=True)
    text = open(script).read().replace('$USER', 'ref_' + secrets.token_hex(4)).replace('$PASS', secrets.token_hex(8))
    sp = os.path.join(d, 'script.run'); open(sp, 'w').write(text)
    env = dict(os.environ, REF_OUT=os.path.abspath(d), REF_SCRIPT=os.path.abspath(sp), REF_SIZE=size, REF_X=str(x))
    x += int(w)
    si = subprocess.STARTUPINFO(); si.dwFlags = subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 4  # SW_SHOWNOACTIVATE
    ps.append((name, subprocess.Popen([exe, '-screen-fullscreen', '0', '-screen-width', w, '-screen-height', h,
        '-logFile', os.path.join(os.path.abspath(d), 'player.log')], env=env, startupinfo=si)))
end = time.time() + timeout
while time.time() < end and any(p.poll() is None for _, p in ps): time.sleep(.2)
for n, p in ps:
    if p.poll() is None: print(n, 'timeout, stopping', p.pid); p.kill()
    os.remove(os.path.join(out, n, 'script.run'))
    lines = open(os.path.join(out, n, 'events.csv')).read().splitlines()
    print(n, len(lines), 'events;', *[l for l in lines if 'EXCEPTION' in l or 'TIMEOUT' in l or 'welcome' in l], sep='\n  ')
