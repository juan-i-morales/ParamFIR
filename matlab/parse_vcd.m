function vcd = parse_vcd(filename)
%PARSE_VCD  Read a Value Change Dump (VCD) file written by xsim or Icarus.
%
%   vcd = parse_vcd(filename)
%
%   vcd.timescale  seconds per time unit of the file
%   vcd.signals    struct array, one element per declared variable:
%       name   variable name (without the bit range)
%       scope  hierarchy, e.g. 'fir_param_tb'
%       id     identifier code used in the file
%       width  number of bits
%       t      times of the value changes (file time units, column vector)
%       v      unsigned value after each change (NaN if any bit is x or z)
%
%   Notes
%   - Identifier codes are arbitrary printable characters (including '!',
%     '"', '#' and '$'), so the header is parsed by position, not by token.
%   - Vector values with fewer digits than the width are left-extended
%     following the VCD rules: 0 and 1 with '0', x with 'x', z with 'z'.
%   - Real-valued variables are ignored. Works in MATLAB and GNU Octave and
%     needs no toolboxes.
%
%   Author: Juan Ignacio Morales
%   Year:   2026

txt   = fileread(filename);
lines = regexp(txt, '\r?\n', 'split');
nl    = numel(lines);

sig       = struct('name', {}, 'scope', {}, 'id', {}, 'width', {}, 't', {}, 'v', {});
scope     = {};
timescale = 1e-12;
units     = struct('fs', 1e-15, 'ps', 1e-12, 'ns', 1e-9, 'us', 1e-6, 'ms', 1e-3, 's', 1);

% ---- Header ---------------------------------------------------------------
i = 1;
while i <= nl
    ln = strtrim(lines{i});
    i  = i + 1;
    if strncmp(ln, '$timescale', 10)
        % The value may be on the same line or on the following ones.
        body = ln(11:end);
        while isempty(strfind(body, '$end')) && i <= nl
            body = [body ' ' lines{i}]; %#ok<AGROW>
            i = i + 1;
        end
        tok = regexp(body, '(\d+)\s*(fs|ps|ns|us|ms|s)', 'tokens', 'once');
        if ~isempty(tok)
            timescale = str2double(tok{1}) * units.(tok{2});
        end
    elseif strncmp(ln, '$scope', 6)
        tok = regexp(ln, '^\$scope\s+\S+\s+(\S+)', 'tokens', 'once');
        if ~isempty(tok), scope{end+1} = tok{1}; end %#ok<AGROW>
    elseif strncmp(ln, '$upscope', 8)
        if ~isempty(scope), scope(end) = []; end
    elseif strncmp(ln, '$var', 4)
        tok = regexp(ln, '^\$var\s+(\S+)\s+(\d+)\s+(\S+)\s+(\S+)', 'tokens', 'once');
        if ~isempty(tok)
            k = numel(sig) + 1;
            sig(k).name  = tok{4};
            sig(k).scope = strjoin_cell(scope, '.');
            sig(k).id    = tok{3};
            sig(k).width = str2double(tok{2});
            sig(k).t     = [];
            sig(k).v     = [];
        end
    elseif strncmp(ln, '$enddefinitions', 15)
        break
    end
end

nsig = numel(sig);
ids  = {sig.id};

% ---- Value changes ----------------------------------------------------------
cap = 4096;
T = cell(1, nsig);  V = cell(1, nsig);  cnt = zeros(1, nsig);
for k = 1:nsig
    T{k} = zeros(cap, 1);  V{k} = zeros(cap, 1);
end

cur_t = 0;
for j = i:nl
    ln = lines{j};
    if isempty(ln), continue; end
    c = ln(1);
    if c == '#'
        cur_t = str2double(ln(2:end));
        continue
    elseif c == '$'
        continue                               % $dumpvars, $end, ...
    elseif any(c == '01xXzZ')
        id  = strtrim(ln(2:end));
        val = double(c == '1');
        if any(c == 'xXzZ'), val = NaN; end
    elseif any(c == 'bB')
        sp = find(ln == ' ', 1);
        if isempty(sp), continue; end
        bits = ln(2:sp-1);
        id   = strtrim(ln(sp+1:end));
        k    = find(strcmp(ids, id), 1);
        if isempty(k), continue; end
        val = bits_to_value(bits, sig(k).width);
    else
        continue                               % real values and anything else
    end
    k = find(strcmp(ids, id), 1);
    if isempty(k), continue; end
    cnt(k) = cnt(k) + 1;
    if cnt(k) > numel(T{k})                    % grow the buffers
        T{k} = [T{k}; zeros(numel(T{k}), 1)];
        V{k} = [V{k}; zeros(numel(V{k}), 1)];
    end
    T{k}(cnt(k)) = cur_t;
    V{k}(cnt(k)) = val;
end

for k = 1:nsig
    sig(k).t = T{k}(1:cnt(k));
    sig(k).v = V{k}(1:cnt(k));
end

vcd.timescale = timescale;
vcd.signals   = sig;
end


function val = bits_to_value(bits, width)
% Binary string (may contain x/z) to an unsigned number; NaN if x or z.
if any(bits == 'x' | bits == 'X' | bits == 'z' | bits == 'Z')
    val = NaN;
    return
end
if numel(bits) < width
    bits = [repmat('0', 1, width - numel(bits)) bits];
end
val = sum((bits == '1') .* 2 .^ (numel(bits)-1:-1:0));
end


function s = strjoin_cell(c, sep)
% strjoin replacement (older Octave versions lack it).
if isempty(c)
    s = '';
    return
end
s = c{1};
for k = 2:numel(c)
    s = [s sep c{k}]; %#ok<AGROW>
end
end
