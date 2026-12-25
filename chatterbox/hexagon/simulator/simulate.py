"""Runs the emulated job in QEMU, the matrix unit's sums in matrix-unit.c beside it, and writes the answer that the phone must give to the last bit.

    python simulate.py <folder with job.bin, layout.txt and weights.bin> <expected.bin> --tools <folder with runner and matrix-unit>

QEMU knows V73's scalar and vector instructions but not the matrix unit. hmx.h replaces each of its packets and hands the sums on. It stops with code 25 where a matrix read
crosses a page of 4 MB, with 21 to 24 where a packet is none that it knows. Fast memory holds random bytes at the start, because nothing may count on what was there."""
import argparse, os, struct, subprocess, time
import numpy as np

a = argparse.ArgumentParser(); a.add_argument('job'); a.add_argument('expected'); a.add_argument('--tools', required=True); a = a.parse_args()
about = dict(line.rstrip('\r\n').split('=', 1) for line in open(a.job + '/layout.txt'))
number = lambda name: int(about[name])
code, weights = (open(a.job + '/' + name, 'rb').read() for name in ('job.bin', 'weights.bin'))
up = lambda n, to: (n + to - 1) // to * to

fast = up(128, 4 << 20)                                                   # on a page's start, as the phone gives it
given = up(fast + number('FastBytes'), 4096); back = up(given + len(weights), 4096)
at = up(back + number('OutputBytes'), 65536); stubs = up(at + len(code), 128); end = stubs + (1 << 19); step = up(end, 65536); size = step + 4096
image = bytearray(size); image[fast:fast + number('FastBytes')] = np.random.default_rng(1).integers(0, 256, number('FastBytes'), 'u1').tobytes()
image[given:given + len(weights)] = weights; image[at:at + len(code)] = code
want = number('Head') + number('At') + number('Bytes')
image[:28] = struct.pack('<7I', 1, step, back, want, at, up(end - at, 65536), stubs)
image[step:step + 32] = struct.pack('<8I', 0, at, fast, given, 0, 0, 1, back)

shared = '/dev/shm/%d-chatterbox.mem' % os.getpid(); helper = None; began = time.time()
try:
    with open(shared, 'wb') as f: f.write(image); f.truncate(size + 65536)   # the ring through which the two talk comes after the memory
    helper = subprocess.Popen([a.tools + '/matrix-unit', shared, str(size)])
    run = subprocess.run(['qemu-hexagon', '-cpu', 'v73', a.tools + '/runner', shared, str(size), 'shared'], capture_output=True)
finally:
    if helper: helper.kill(); helper.wait()
    if os.path.exists(shared): os.remove(shared)
if run.returncode: raise SystemExit('The simulated job stopped with %d. %s' % (run.returncode, run.stderr[-300:]))
answer = run.stdout[12:]                                                 # after the counters of the one step
if int.from_bytes(answer[44:48], 'little') != 1: raise SystemExit('The simulated job did not reach its end.')
first = number('Head') + number('At'); open(a.expected, 'wb').write(answer[first:first + number('Bytes')])
print('simulated in %.0f s, %d threads, %d turns' % (time.time() - began, number('Threads'), number('Turns')))
