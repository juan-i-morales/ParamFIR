function res = analyze_fir_vcd(run_dir, varargin)
%ANALYZE_FIR_VCD  Time and frequency analysis of a run of run_fir.tcl.
%
%   res = analyze_fir_vcd(run_dir)
%   res = analyze_fir_vcd(run_dir, 'plots', false, 'save', false, ...)
%
%   run_dir is a folder sim_runs/<config>/ written with vcd=1. It must hold
%   waves.vcd, sim_cfg.vh and the coefficients file (M<taps>_coefficients.dat).
%
%   Steps
%     1. Read the VCD and sample data_in and data_out just before every
%        rising edge of clk (the values the DUT sees at that edge).
%     2. Build a bit-exact fixed-point model from the quantized coefficients
%        (full-precision sum, round half-up, saturation) and search the lag
%        (and, for firx2_param, the zero-insertion phase) that matches the
%        simulated output. The measured lag is compared with the documented
%        latency.
%     3. Time-domain figures: input, output, model and error.
%     4. Frequency-domain analysis: Hann-window spectra, tone amplitudes at
%        the input and output, and measured gain against |H(f)| of the
%        quantized filter (fir_param only).
%
%   Options (name, value)
%     'dut'      'fir_param' | 'firx2_param' (default: taken from the folder name)
%     'plots'    draw the figures (default true)
%     'save'     save the figures as PNG in run_dir (default true)
%     'max_lag'  largest lag searched, in clock cycles (default 8)
%
%   res fields: lag, phase, n_compared, n_mismatch, max_err_lsb, rms_err_lsb,
%   tones and images (struct arrays), floor_dbfs, spur_dbfs, pass.
%
%   Latency convention: both signals are sampled just before each rising
%   edge, so an output register that captures x at edge n shows it in sample
%   n+1 (lag 1). The documented latency (fir_param 2, firx2_param 3, in
%   cycles, on top of the group delay of the filter) uses the same convention.
%
%   Author: Juan Ignacio Morales
%   Year:   2026

% ---- Options -----------------------------------------------------------------
opt = struct('dut', '', 'plots', true, 'save', true, 'max_lag', 8);
for k = 1:2:numel(varargin)
    if ~isfield(opt, varargin{k})
        error('analyze_fir_vcd: unknown option "%s"', varargin{k});
    end
    opt.(varargin{k}) = varargin{k+1};
end

% ---- Configuration of the run --------------------------------------------------
cfg = read_sim_cfg(fullfile(run_dir, 'sim_cfg.vh'));
DB  = cfg.DataBits;
CB  = cfg.CoeffBits;
NC  = cfg.NCoeff;

if isempty(opt.dut)
    [~, folder] = fileparts(regexprep(run_dir, '[\\/]+$', ''));
    tok = regexp(folder, '^(firx2_param|fir_param)', 'tokens', 'once');
    if isempty(tok)
        error('analyze_fir_vcd: cannot infer the DUT from "%s"; use the ''dut'' option', folder);
    end
    opt.dut = tok{1};
end
is_x2 = strcmp(opt.dut, 'firx2_param');
if is_x2
    doc_latency = 3;  shift = CB - 2;
else
    doc_latency = 2;  shift = CB - 1;
end

hq = read_hex_words(fullfile(run_dir, cfg.Coeff_File), CB);
if numel(hq) ~= NC
    error('analyze_fir_vcd: %d coefficients read, sim_cfg.vh says NCoeff = %d', numel(hq), NC);
end

% ---- VCD -----------------------------------------------------------------------
vcd = parse_vcd(fullfile(run_dir, 'waves.vcd'));
clk = get_signal(vcd, 'clk');
din = get_signal(vcd, 'data_in');
dou = get_signal(vcd, 'data_out');
rst = get_signal(vcd, 'rst', true);                  % optional

% Rising edges of the clock.
tc = clk.t;  vc = clk.v;
edge_idx = find(vc(2:end) == 1 & vc(1:end-1) == 0) + 1;
te = tc(edge_idx);
ns = numel(te);
if ns < 3 * NC
    error('analyze_fir_vcd: only %d clock edges in the VCD', ns);
end
fs = 1 / (median(diff(te)) * vcd.timescale);

x_s = to_signed(sample_before(din, te), din.width);
y_s = to_signed(sample_before(dou, te), dou.width);
if ~isempty(rst)
    r_s = sample_before(rst, te);
else
    r_s = [];
end

% First sample on which the DUT is out of reset. If the VCD never shows the
% reset (for example vcd_skip_us > 0), the model starts from an unknown state
% and the first samples are excluded from the comparison.
warm = 0;
n0   = 1;
if ~isempty(r_s) && any(r_s == 1)
    last_rst = find(r_s == 1, 1, 'last');
    n0 = last_rst + 1;
else
    warm = NC + opt.max_lag;
    fprintf('note: reset not seen in the VCD, the first %d samples are not compared\n', warm);
end
xk = x_s(n0:end);
if any(isnan(xk))
    error('analyze_fir_vcd: data_in contains x/z values after reset');
end
K = numel(xk);

% ---- Bit-exact model and lag search ---------------------------------------------
phases = 0;
if is_x2, phases = [0 1]; end
best = struct('n_mis', inf);
for ph = phases
    xu = xk;
    if is_x2
        xu = xk .* (mod((0:K-1)' + ph, 2) == 0);
    end
    acc = filter(hq, 1, xu);
    ym  = round_shift_sat(acc, shift, DB);
    for L = 0:opt.max_lag
        idx = (n0 + L) : (n0 + L + K - 1);
        ok  = idx <= ns;
        k1  = warm + 1;                              % first compared model sample
        sel = find(ok);  sel = sel(sel >= k1);
        if isempty(sel), continue; end
        yd  = y_s(idx(sel));
        n_mis = sum(isnan(yd(:)) | yd(:) ~= ym(sel));
        if n_mis < best.n_mis
            best = struct('n_mis', n_mis, 'lag', L, 'phase', ph, 'sel', sel, ...
                          'idx', idx, 'ym', ym, 'acc', acc, 'xu', xu);
        end
    end
end
if ~isfield(best, 'sel')
    error('analyze_fir_vcd: no samples to compare (VCD too short?)');
end
sel = best.sel;
yd  = y_s(best.idx(sel));
ym  = best.ym(sel);
err = yd - ym;
% Rounding error against the ideal (infinite-precision) output.
ideal   = best.acc(sel) / 2^shift;
r_err   = yd - ideal;
r_err   = r_err(abs(ideal) < 2^(DB-1) - 1);          % ignore saturated samples

res.lag         = best.lag;
res.phase       = best.phase;
res.n_compared  = numel(sel);
res.n_mismatch  = best.n_mis;
res.max_err_lsb = max(abs(err));
res.rms_err_lsb = sqrt(mean(r_err .^ 2));
res.pass        = (best.n_mis == 0) && (numel(sel) > 0);

fprintf('\n=== %s ===\n', run_dir);
fprintf('DUT %s | DataBits %d | CoeffBits %d | NCoeff %d | f_clk %.4g MHz | %d clock edges\n', ...
        opt.dut, DB, CB, NC, fs / 1e6, ns);
fprintf('Lag found    : %d cycles (documented latency: %d)', best.lag, doc_latency);
if best.lag ~= doc_latency, fprintf('   <-- differs'); end
fprintf('\n');
if is_x2
    fprintf('Insertion phase: %d (sample k is kept when mod(k + phase, 2) == 0)\n', best.phase);
end
fprintf('Bit-exact    : %d of %d samples differ from the model -> %s\n', ...
        res.n_mismatch, res.n_compared, ternary(res.pass, 'PASS', 'FAIL'));
fprintf('Rounding err.: max |DUT - model| = %g LSB, rms vs ideal = %.3f LSB (ideal 0.289)\n', ...
        res.max_err_lsb, res.rms_err_lsb);

% ---- Frequency analysis ------------------------------------------------------------
% Steady-state segment: skip the filter transient and stop at the end of the
% input (the testbench then feeds zeros to flush the filter).
skip = NC + best.lag;
a1   = n0 + skip;
a2   = min(ns - best.lag, find(x_s ~= 0 & ~isnan(x_s), 1, 'last'));
if a2 - a1 + 1 < 64
    warning('analyze_fir_vcd: only %d samples in steady state, spectrum skipped', a2 - a1 + 1);
    res.tones = [];  res.floor_dbfs = NaN;  res.spur_dbfs = NaN;
    return
end
ys = y_s(a1+best.lag : a2+best.lag);
if is_x2
    % The DUT keeps one of every two samples: analyze the input at fs/2.
    kept = a1:a2;
    kept = kept(mod((kept - n0) + best.phase, 2) == 0);
    xs    = x_s(kept);
    fs_in = fs / 2;
else
    xs    = x_s(a1:a2);
    fs_in = fs;
end
FS = 2^(DB-1);

[fxi, Ax, Px, swx] = tone_spectrum(xs, fs_in);
[fx,  Ay, Py, swy] = tone_spectrum(ys, fs);
nb = numel(fx);

% Two strongest tones at the input (local maxima at least 5 bins apart).
pk = find(Ax(2:end-1) > Ax(1:end-2) & Ax(2:end-1) >= Ax(3:end)) + 1;
[~, ord] = sort(Ax(pk), 'descend');
pk = pk(ord);
tones_bin = [];
for k = 1:numel(pk)
    if isempty(tones_bin) || all(abs(pk(k) - tones_bin) > 4)
        tones_bin(end+1) = pk(k); %#ok<AGROW>
    end
    if numel(tones_bin) == 2, break; end
end

tones  = struct('f', {}, 'a_in_dbfs', {}, 'a_out_dbfs', {}, 'gain_db', {}, 'h_db', {});
images = tones;
mask = false(nb, 1);
mask(1:3) = true;                                         % DC and its leakage
H_db = @(f) 20*log10(abs(freq_response(hq / 2^(CB-1), f, fs)));
for k = 1:numel(tones_bin)
    b = tones_bin(k);
    % Frequency refined by parabolic interpolation of the log magnitude.
    f_t = fxi(b);
    if b > 1 && b < numel(fxi)
        la = log(Ax(b-1)); lb = log(Ax(b)); lc = log(Ax(b+1));
        d  = 0.5 * (la - lc) / (la - 2*lb + lc);
        if isfinite(d) && abs(d) <= 0.5, f_t = fxi(b) + d * (fxi(2) - fxi(1)); end
    end
    a_in = lobe_amplitude(fxi, Px, swx, numel(xs), f_t) / FS;
    f_list = f_t;
    if is_x2, f_list = [f_t, fs_in - f_t]; end            % tone and its image
    for m = 1:numel(f_list)
        a_out = lobe_amplitude(fx, Py, swy, numel(ys), f_list(m)) / FS;
        t.f          = f_list(m);
        t.a_in_dbfs  = 20*log10(max(a_in,  1e-12));
        t.a_out_dbfs = 20*log10(max(a_out, 1e-12));
        t.gain_db    = t.a_out_dbfs - t.a_in_dbfs;
        t.h_db       = H_db(f_list(m));
        if m == 1, tones(k) = t; else, images(k) = t; end
        [~, c] = min(abs(fx - f_list(m)));
        mask(max(c-8, 1) : min(c+8, nb)) = true;
    end
end
res.tones  = tones;
res.images = images;

% Noise floor and largest spur of the output outside the tones and images.
rest = Ay(~mask) / FS;
res.floor_dbfs = 20*log10(max(median(rest), 1e-12));
res.spur_dbfs  = 20*log10(max(max(rest), 1e-12));

fprintf('\nTones (amplitude in dBFS, Hann window, %d output samples, %.1f kHz/bin)\n', ...
        numel(ys), (fx(2)-fx(1)) / 1e3);
fprintf('  component  f (MHz)   input    output   gain (dB)   |H| model (dB)\n');
all_t = [tones, images];
for k = 1:numel(all_t)
    kind = 'tone ';
    if k > numel(tones), kind = 'image'; end
    fprintf('  %9s  %7.3f  %7.2f  %7.2f  %9.2f   %14.2f\n', kind, all_t(k).f/1e6, ...
            all_t(k).a_in_dbfs, all_t(k).a_out_dbfs, all_t(k).gain_db, all_t(k).h_db);
end
fprintf('Output floor (median) %.1f dBFS, largest other bin %.1f dBFS\n', ...
        res.floor_dbfs, res.spur_dbfs);

% ---- Figures ------------------------------------------------------------------------
if opt.plots
    % Time domain
    n  = (0:numel(sel)-1)';
    tm = (best.idx(sel)' - 1) / fs * 1e6;                 % time of the output samples, us
    f1 = figure('Name', 'FIR time domain', 'Position', [100 100 700 560]);
    subplot(3,1,1);
    plot(((n0:ns)' - 1) / fs * 1e6, x_s(n0:end), 'LineWidth', 1);
    grid on; xlabel('Time (\mus)'); ylabel('Code'); title('data\_in (DUT input)');
    subplot(3,1,2);
    plot(tm, yd, 'LineWidth', 1); hold on;
    plot(tm, ym, '--', 'LineWidth', 1);
    grid on; xlabel('Time (\mus)'); ylabel('Code');
    title(sprintf('data\\_out (lag %d) and bit-exact model', best.lag));
    legend('Simulation', 'Model', 'Location', 'best');
    subplot(3,1,3);
    plot(tm, err, 'LineWidth', 1);
    grid on; xlabel('Time (\mus)'); ylabel('LSB');
    title(sprintf('Simulation - model: %d of %d samples differ', res.n_mismatch, res.n_compared));

    % Frequency domain
    f2 = figure('Name', 'FIR frequency domain', 'Position', [150 80 700 600]);
    subplot(3,1,1);
    plot(fxi/1e6, 20*log10(max(Ax/FS, 1e-12)), 'LineWidth', 1); grid on;
    xlim([0 fs/2e6]); ylim([-140 0]); xlabel('Frequency (MHz)'); ylabel('dBFS');
    title(sprintf('Input spectrum (%g MS/s)', fs_in / 1e6));
    for k = 1:numel(tones)
        text(tones(k).f/1e6, tones(k).a_in_dbfs + 6, sprintf('%.2f MHz', tones(k).f/1e6), ...
             'HorizontalAlignment', 'center');
    end
    subplot(3,1,2);
    plot(fx/1e6, 20*log10(max(Ay/FS, 1e-12)), 'LineWidth', 1); grid on;
    xlim([0 fs/2e6]); ylim([-140 0]); xlabel('Frequency (MHz)'); ylabel('dBFS');
    title(sprintf('Output spectrum (%g MS/s)', fs / 1e6));
    subplot(3,1,3);
    Hc = 20*log10(max(abs(freq_response(hq / 2^(CB-1), fx, fs)), 1e-12));
    plot(fx/1e6, Hc, 'LineWidth', 1); hold on;
    plot([tones.f]/1e6, [tones.gain_db], 'o', 'LineWidth', 1.5);
    names = {'|H(f)| model', 'Tones'};
    if ~isempty(images)
        plot([images.f]/1e6, [images.gain_db], 'x', 'LineWidth', 1.5);
        names{end+1} = 'Images';
    end
    grid on; xlim([0 fs/2e6]); ylim([-100 5]); xlabel('Frequency (MHz)'); ylabel('dB');
    title('|H(f)| of the quantized filter and measured levels');
    legend(names{:}, 'Location', 'northeast');
    if opt.save
        print(f1, fullfile(run_dir, 'analysis_time.png'),      '-dpng', '-r150');
        print(f2, fullfile(run_dir, 'analysis_frequency.png'), '-dpng', '-r150');
        fprintf('\nFigures saved in %s\n', run_dir);
    end
end
end


% =========================================================================
% Local functions
% =========================================================================
function cfg = read_sim_cfg(path)
% Parameters written by run_fir.tcl in sim_cfg.vh.
txt = fileread(path);
tok = regexp(txt, 'parameter\s+(\w+)\s*=\s*([^;]+);', 'tokens');
cfg = struct();
for k = 1:numel(tok)
    val = strtrim(tok{k}{2});
    if ~isempty(val) && val(1) == '"'
        cfg.(tok{k}{1}) = strrep(val, '"', '');
    else
        cfg.(tok{k}{1}) = str2double(val);
    end
end
need = {'DataBits', 'CoeffBits', 'NCoeff', 'Coeff_File'};
for k = 1:numel(need)
    if ~isfield(cfg, need{k})
        error('analyze_fir_vcd: %s not found in %s', need{k}, path);
    end
end
end


function codes = read_hex_words(path, nbits)
% One two's-complement hex word per line (the .dat files of fir_coeff.py).
words = regexp(strtrim(fileread(path)), '\s+', 'split');
words = words(~cellfun(@isempty, words));
codes = zeros(numel(words), 1);
for k = 1:numel(words)
    codes(k) = hex2dec(words{k});
end
codes = to_signed(codes, nbits);
end


function s = get_signal(vcd, name, optional)
% Signal of the VCD by name (first match).
if nargin < 3, optional = false; end
idx = find(strcmp({vcd.signals.name}, name), 1);
if isempty(idx)
    if optional
        s = [];  return
    end
    names = sprintf(' %s', vcd.signals.name);
    error('analyze_fir_vcd: signal "%s" not in the VCD (available:%s)', name, names);
end
s = vcd.signals(idx);
% Keep the last value written at each time stamp and add a leading NaN so
% that every query time has a previous value.
[tu, iu] = unique(s.t, 'last');
s.t = [-1; tu(:)];
s.v = [NaN; s.v(iu(:))];
end


function v = sample_before(s, tq)
% Value of the signal immediately before each time in tq (strictly earlier
% change), i.e. what a clocked register sees at that edge.
[~, bin] = histc(tq - 0.5, [s.t(:); Inf]);
v = nan(size(tq));
ok = bin > 0;
v(ok) = s.v(bin(ok));
end


function s = to_signed(u, nbits)
s = u;
neg = u >= 2^(nbits-1);
s(neg) = u(neg) - 2^nbits;
end


function y = round_shift_sat(acc, shift, nbits)
% Arithmetic shift with half-up rounding and saturation (as in the RTL).
y = floor((acc + 2^(shift-1)) / 2^shift);
y = min(max(y, -2^(nbits-1)), 2^(nbits-1) - 1);
end


function [f, A, P, sw] = tone_spectrum(x, fs)
% One-sided Hann-windowed spectrum: amplitude (coherent-gain corrected),
% squared magnitude of every bin and window energy.
N = numel(x);
w = 0.5 - 0.5 * cos(2*pi*(0:N-1)' / (N-1));              % Hann (symmetric)
X = fft(x(:) .* w);
nb = floor(N/2) + 1;
X = X(1:nb);
f = (0:nb-1)' * fs / N;
A = 2 * abs(X) / sum(w);
P = abs(X) .^ 2;
sw = sum(w .^ 2);
end


function a = lobe_amplitude(f, P, sw, N, f0)
% Tone amplitude from the energy in the main lobe around f0.
[~, b] = min(abs(f - f0));
nbhd = max(b-2, 1) : min(b+2, numel(P));
a = 2 * sqrt(sum(P(nbhd)) / (N * sw));
end


function H = freq_response(h, f, fs)
% DTFT of h evaluated at the frequencies f (Hz).
n = (0:numel(h)-1)';
f = f(:).';
H = (h(:).' * exp(-1j * 2*pi * (n * f) / fs)).';
end


function out = ternary(c, a, b)
if c, out = a; else, out = b; end
end