%RUN_FIR_ANALYSIS  Analyze one run of scripts/run_fir.tcl (made with vcd=1).
%
%   Edit the CONFIGURATION block and run the script (F5 or run_fir_analysis).
%   It adds matlab/ to the path, checks that the run folder has what the
%   analysis needs, calls analyze_fir_vcd and prints a short summary.
%
%   Author: Juan Ignacio Morales
%   Year:   2026

clear; close all; clc;

% ---- CONFIGURATION -------------------------------------------------------------
run_name = 'fir_param_t14_c16_d16';  % folder in sim_runs/ (empty: list the available ones)
dut      = '';                       % '' = infer from the folder name, or 'fir_param' / 'firx2_param'
do_plots = true;                     % draw the figures
do_save  = true;                     % save the PNGs in the run folder
max_lag  = 8;                        % largest lag searched (clock cycles)
% --------------------------------------------------------------------------------

% Paths: this script lives in <repo>/matlab/
here = fileparts(mfilename('fullpath'));
if isempty(here), here = pwd; end
addpath(here);
repo = fileparts(here);
runs = fullfile(repo, 'sim_runs');

% Runs that contain a VCD
d = dir(fullfile(runs, '*'));
d = d([d.isdir] & ~ismember({d.name}, {'.', '..'}));
avail = {};
for k = 1:numel(d)
    if exist(fullfile(runs, d(k).name, 'waves.vcd'), 'file')
        avail{end+1} = d(k).name; %#ok<SAGROW>
    end
end
if isempty(run_name) || ~ismember(run_name, avail)
    fprintf('Runs with waves.vcd in %s:\n', runs);
    fprintf('  %s\n', avail{:});
    if isempty(run_name)
        error('run_fir_analysis: set run_name in the CONFIGURATION block.');
    else
        error('run_fir_analysis: "%s" has no waves.vcd (generate it with vcd=1).', run_name);
    end
end
run_dir = fullfile(runs, run_name);

% Analysis
args = {'plots', do_plots, 'save', do_save, 'max_lag', max_lag};
if ~isempty(dut), args = [args {'dut', dut}]; end
res = analyze_fir_vcd(run_dir, args{:});

% Summary
fprintf('\n--- Summary: %s ---\n', run_name);
fprintf('Bit-exact vs model : %s (%d of %d samples differ)\n', ...
        ternary(res.pass, 'PASS', 'FAIL'), res.n_mismatch, res.n_compared);
fprintf('Lag                : %d cycles\n', res.lag);
fprintf('Max error          : %g LSB\n', res.max_err_lsb);
for k = 1:numel(res.tones)
    fprintf('Tone %d             : %.3f MHz, gain %.2f dB\n', ...
            k, res.tones(k).f / 1e6, res.tones(k).gain_db);
end
fprintf('Floor / largest bin: %.1f / %.1f dBFS\n', res.floor_dbfs, res.spur_dbfs);

function out = ternary(c, a, b)
if c, out = a; else, out = b; end
end