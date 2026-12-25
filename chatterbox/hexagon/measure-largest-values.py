"""Measures largest-values.safetensors: for each tensor of the vocoder and each of its channels, the largest value over some sentences.

    python measure-largest-values.py <vocoder.safetensors> <largest-values.safetensors> <mel.f32> [<mel.f32> ...]

Only for measuring again, for instance for another version of the weights. Nothing that runs on the phone or the PC needs it, or PyTorch. The file here was measured on ten sentences,
five in the makers' built-in voice and five in one of Kokoro's. A mel is 80 bands by frames, 32-bit floats. The names are Chatterbox's own, with noise_res for its source stacks:
  mel, h   what goes in: the mel, and the source's spectra (9 real parts, 9 imaginary)
  pre      after the first convolution          up0..2    after a transposed convolution     down0..2   the source at that rate
  in0..2   the two together                     two0..2   a third of the first two stacks    out0..2    the mean of three stacks
  <stack>.<n>.s1, c1, s2, c2, x   inside a residual stack: Snake, convolution, Snake, convolution, sum
  post     the answer: 9 log levels and 9 angles"""
import sys
import numpy as np, torch, torch.nn.functional as F
from safetensors.numpy import save_file
from safetensors.torch import load_file

W, stored = {}, {k[8:]: v.float() for k, v in load_file(sys.argv[1]).items() if k.startswith('mel2wav.')}
for k, v in stored.items():
    if k.endswith('original0'):                                          # stored as a length and a direction
        u = stored[k[:-1] + '1']; W[k.replace('.parametrizations.weight.original0', '.weight')] = u * (v / u.flatten(1).norm(dim=1).reshape(v.shape))
    elif not k.endswith('original1'): W[k] = v
top = {}
def keep(name, x): top[name] = np.maximum(top.get(name, 0), x[0].abs().amax(1).numpy()); return x
def conv(name, x, **how): return F.conv1d(x, W[name + '.weight'], W[name + '.bias'], **how)

def stack(name, label, x, kernel):
    snake = lambda x, a: x + torch.sin(a * x) ** 2 / a
    for j, gap in enumerate((1, 3, 5)):
        first, second = (W['%s.activations%d.%d.alpha' % (name, n, j)].reshape(1, -1, 1) for n in (1, 2)); at = '%s.%d.' % (label, j)
        y = keep(at + 's1', snake(x, first)); y = keep(at + 'c1', conv('%s.convs1.%d' % (name, j), y, padding=(kernel - 1) * gap // 2, dilation=gap))
        y = keep(at + 's2', snake(y, second)); y = keep(at + 'c2', conv('%s.convs2.%d' % (name, j), y, padding=(kernel - 1) // 2)); x = keep(at + 'x', x + y)
    return x

def source(mel):                                                          # nine harmonics of the pitch and a little noise, as spectra
    x = mel
    for i in range(0, 10, 2): x = F.elu(conv('f0_predictor.condnet.%d' % i, x, padding=1))
    f = (x.transpose(1, 2) @ W['f0_predictor.classifier.weight'].T + W['f0_predictor.classifier.bias']).abs()[..., 0].repeat_interleave(480, -1)[:, None]
    torch.manual_seed(5); start = torch.rand(1, 9, 1) * 2 - 1; start[:, 0] = 0; voiced = (f > 10).float(); turns = (f * torch.arange(1, 10)[None, :, None] / 24000).double().cumsum(-1) % 1
    wave = .1 * torch.sin(2 * np.pi * turns.float() + np.pi * start) * voiced + (voiced * .003 + (1 - voiced) * .1 / 3) * torch.randn(1, 9, f.shape[-1])
    sound = torch.tanh(wave.transpose(1, 2) @ W['m_source.l_linear.weight'].T + W['m_source.l_linear.bias'])[..., 0]
    z = torch.stft(sound, 16, 4, 16, window=torch.hann_window(16), return_complex=True); return torch.cat([z.real, z.imag], 1)

with torch.no_grad():
    for path in sys.argv[3:]:
        mel = torch.from_numpy(np.fromfile(path, '<f4').reshape(80, -1).copy())[None]; h = keep('h', source(mel)); x = keep('pre', conv('conv_pre', keep('mel', mel), padding=3))
        for i, (up, kernel, every, inside) in enumerate(((8, 16, 15, 7), (5, 11, 3, 7), (3, 7, 1, 11))):
            x = keep('up%d' % i, F.conv_transpose1d(F.leaky_relu(x, .1), W['ups.%d.weight' % i], W['ups.%d.bias' % i], stride=up, padding=(kernel - up) // 2))
            if i == 2: x = F.pad(x, (1, 0), mode='reflect')
            s = keep('down%d' % i, conv('source_downs.%d' % i, h, stride=every, padding=every // 2)); x = keep('in%d' % i, x + stack('source_resblocks.%d' % i, 'noise_res.%d' % i, s, inside))
            b = [stack('resblocks.%d' % (3 * i + j), 'resblocks.%d' % (3 * i + j), x, k) for j, k in enumerate((3, 7, 11))]; keep('two%d' % i, (b[0] + b[1]) / 3); x = keep('out%d' % i, sum(b) / 3)
        keep('post', conv('conv_post', F.leaky_relu(x), padding=3)); print(path, mel.shape[-1], 'frames')
save_file({'mel2wav.' + k: v.astype('<f4') for k, v in top.items()}, sys.argv[2])
