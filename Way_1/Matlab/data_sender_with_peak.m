clear;
clc;

% =========================================================================
% Vibration Data Sender — Full Fault Classifier -> Unity
% NOW: All active faults sent simultaneously (no priority override)
% Format per line:
%   "PEAK:<peak1x>,<baseline>,<warn>,<alert>|FAULTS:<f1>;<f2>;...|<samples>"
% Each fault token: "<code>:<msg>"
%   codes: 2=IMBALANCE_WARN 3=IMBALANCE_ALERT
%          4=BEARING_ALERT  5=BEARING_DEFECT
%          6=MISALIGN_WARN  7=MISALIGN_CONFIRMED
%          8=LOOSENESS_WARN 9=LOOSENESS_CONFIRMED
%   If no faults: "FAULTS:1:NORMAL"
%   If calibrating: "FAULTS:0:CALIBRATING"
% =========================================================================

server = tcpserver("0.0.0.0", 5000);
disp("Waiting for Unity connection...");
while ~server.Connected
    pause(0.1);
end
disp("Unity Connected");

d = daq("ni");
d.Rate = 25600;
ch = addinput(d, "cDAQ1Mod1", "ai1", "Accelerometer");
ch.Sensitivity = 0.009697;

chunk_duration    = 0.05;
downsample_factor = 400;

% ---- Bandpass filter ----
fs      = 25600;
lowcut  = 20;
highcut = 10000;
Wn      = [lowcut highcut] / (fs/2);
[b, a]  = butter(4, Wn, 'bandpass');

% ---- Rotational frequency + FFT ----
spindle_speed_hz = 160;
fft_window_sec   = 1.0;
fft_tol_hz       = 5;
nfft             = 2^nextpow2(fs * fft_window_sec);
fft_buffer       = zeros(round(fs*fft_window_sec), 1);

% ---- Bearing parameters ----
Nb    = 12;
Db    = 4.762e-3;
Dp    = 23.5e-3;
theta = 15;
fr    = spindle_speed_hz;

f_cage  = (fr/2)      * (1 - (Db/Dp)*cosd(theta));
f_outer = Nb * (fr/2) * (1 - (Db/Dp)*cosd(theta));
f_inner = Nb * (fr/2) * (1 + (Db/Dp)*cosd(theta));
f_ball  = (Dp/(2*Db)) * fr * (1 - ((Db/Dp)*cosd(theta))^2);

fprintf('Bearing defect frequencies:\n');
fprintf('  FTF=%.2fHz  BPFO=%.2fHz  BPFI=%.2fHz  BSF=%.2fHz\n', ...
    f_cage, f_outer, f_inner, f_ball);

defect_freqs = [f_outer, f_inner, f_ball, f_cage];
defect_names = {'BPFO', 'BPFI', 'BSF', 'FTF'};

% ---- Baseline calibration ----
calib_windows   = 10;
calib_peak_vals = zeros(1, calib_windows);
baseline_peak   = [];
warn_thresh     = [];
alert_thresh    = [];
window_count    = 0;

calib_start_delay_sec = 5;
script_start_time     = tic;
calib_started         = false;
noise_floor = 0.05;
fft_counter      = 0;
fft_update_every = 10;

last_peak_1x    = 0;
last_faults_str = 'FAULTS:0:CALIBRATING';

fprintf("Warm-up: %d seconds before calibration. Start spindle now.\n", calib_start_delay_sec);

while true
    data = read(d, seconds(chunk_duration), "OutputFormat", "Matrix");

    n_new      = length(data);
    fft_buffer = [fft_buffer(n_new+1:end); data];

    fft_counter = fft_counter + 1;

    if fft_counter >= fft_update_every
        fft_counter = 0;

        % ---- Compute FFT ----
        filt_buf = filtfilt(b, a, fft_buffer);
        L        = length(filt_buf);
        fft_vals = 2 * abs(fft(filt_buf, nfft) / L);
        fft_half = fft_vals(1:nfft/2+1);
        f_axis   = fs/2 * linspace(0, 1, nfft/2+1);

        get_peak = @(f) max(fft_half( ...
            f_axis >= (f - fft_tol_hz) & f_axis <= (f + fft_tol_hz)));

        amp_1x = get_peak(fr);
        amp_2x = get_peak(2*fr);
        amp_3x = get_peak(3*fr);
        amp_4x = get_peak(4*fr);
        amp_5x = get_peak(5*fr);

        last_peak_1x    = amp_1x;
        harmonic_ref    = mean([amp_1x, amp_2x]);
        higher_harm_avg = mean([amp_3x, amp_4x, amp_5x]);

        elapsed = toc(script_start_time);

        if elapsed < calib_start_delay_sec
            remaining = calib_start_delay_sec - elapsed;
            fprintf("Warm-up: %.0f sec remaining...\n", remaining);
            last_faults_str = 'FAULTS:0:CALIBRATING';

        else
            if ~calib_started
                calib_started = true;
                fprintf("Calibration started...\n");
            end

            if window_count < calib_windows
                window_count = window_count + 1;
                calib_peak_vals(window_count) = amp_1x;
                fprintf("Calib %d/%d  Peak1x=%.6f\n", window_count, calib_windows, amp_1x);

                if window_count == calib_windows
                    baseline_peak = mean(calib_peak_vals);

                    % Safety floor: if baseline is below noise floor,
                    % the spindle was likely not running during calibration
                    % or amplitude is genuinely tiny. Clamp to noise_floor
                    % so warn/alert thresholds remain meaningful.
                    if baseline_peak < noise_floor
                        fprintf("WARNING: baseline (%.6f) below noise floor (%.4f).\n", baseline_peak, noise_floor);
                        fprintf("Spindle may not have been running during calibration.\n");
                        fprintf("Clamping baseline to noise_floor for threshold calculation.\n");
                        baseline_peak = noise_floor;
                    end

                    warn_thresh   = baseline_peak * 2.0;
                    alert_thresh  = baseline_peak * 3.0;
                    fprintf("Baseline=%.6f | Warn=%.6f | Alert=%.6f\n", ...
                        baseline_peak, warn_thresh, alert_thresh);
                end

                last_faults_str = 'FAULTS:0:CALIBRATING';

            else
                % =====================================================
                % FAULT CLASSIFICATION — all faults checked simultaneously
                % Key fix: ratio-based faults now also require absolute
                % amplitude above noise floor, preventing false alarms
                % when amp_1x is near zero (normal nut case)
                % =====================================================
                fault_tokens = {};

                % ---- Noise floor ----
                % Any amplitude below this is considered noise, not a real peak.
                % Set based on your normal-nut FFT — amplitudes there are ~0.07-0.11
                % so anything below 0.05 is likely noise.


                % ---- 1. Bearing defects (BPFO/BPFI/BSF/FTF) ----
                % Require: defect peak > threshold AND defect peak > noise_floor
                % (harmonic_ref comparison still applies but now gated by noise floor)
                for d_idx = 1:length(defect_freqs)
                    peak_def = get_peak(defect_freqs(d_idx));
                    if peak_def < noise_floor
                        continue;   % below noise floor — ignore completely
                    end
                    if peak_def > harmonic_ref * 4
                        fault_tokens{end+1} = sprintf('5:BEARING_DEFECT_%s@%.1fHz', ...
                            defect_names{d_idx}, defect_freqs(d_idx));
                        fprintf('[DEFECT] %s peak=%.4f\n', defect_names{d_idx}, peak_def);
                    elseif peak_def > harmonic_ref * 0.3
                        fault_tokens{end+1} = sprintf('4:BEARING_ALERT_%s@%.1fHz', ...
                            defect_names{d_idx}, defect_freqs(d_idx));
                        fprintf('[BEARING ALERT] %s peak=%.4f\n', defect_names{d_idx}, peak_def);
                    end
                end

                % ---- 2. Misalignment (2x/1x ratio) ----
                % Require: amp_1x > noise_floor AND amp_2x > noise_floor
                % Tightened ratios: 0.75->2.0 (warn), 1.5->3.5 (confirmed)
                % Rationale: your normal nut shows ratio ~1.5 already,
                % so warn threshold must be well above that to avoid false alarms.
                % True misalignment typically pushes ratio > 3-4x.
                if amp_1x > noise_floor && amp_2x > noise_floor
                    ratio_2x = amp_2x / amp_1x;
                    if ratio_2x > 3.5
                        fault_tokens{end+1} = sprintf('7:MISALIGN_CONFIRMED_2x/1x=%.2f', ratio_2x);
                        fprintf('[MISALIGN CONFIRMED] 2x/1x=%.2f\n', ratio_2x);
                    elseif ratio_2x > 2.0
                        fault_tokens{end+1} = sprintf('6:MISALIGN_WARN_2x/1x=%.2f', ratio_2x);
                        fprintf('[MISALIGN WARN] 2x/1x=%.2f\n', ratio_2x);
                    end
                end

                % ---- 3. Looseness (higher harmonic floor) ----
                % Require: amp_1x > noise_floor AND higher harmonics > noise_floor
                % Tightened: avg3-5x/1x > 1.0 (warn), > 2.0 (confirmed)
                % Rationale: your normal nut already shows elevated higher harmonics
                % relative to a weak 1x. True looseness creates a much broader
                % harmonic series that dramatically exceeds the fundamental.
                if amp_1x > noise_floor && higher_harm_avg > noise_floor
                    loose_ratio = higher_harm_avg / amp_1x;
                    if loose_ratio > 2.0
                        fault_tokens{end+1} = sprintf('9:LOOSENESS_CONFIRMED_avg3-5x/1x=%.2f', loose_ratio);
                        fprintf('[LOOSENESS CONFIRMED] ratio=%.2f\n', loose_ratio);
                    elseif loose_ratio > 1.0
                        fault_tokens{end+1} = sprintf('8:LOOSENESS_WARN_avg3-5x/1x=%.2f', loose_ratio);
                        fprintf('[LOOSENESS WARN] ratio=%.2f\n', loose_ratio);
                    end
                end

                % ---- 4. Imbalance (1x vs baseline) ----
                % Unchanged — already absolute-amplitude based via baseline
                if ~isempty(baseline_peak)
                    if amp_1x >= alert_thresh
                        fault_tokens{end+1} = sprintf('3:IMBALANCE_ALERT_peak=%.4f', amp_1x);
                        fprintf('[IMBALANCE ALERT] peak=%.4f\n', amp_1x);
                    elseif amp_1x >= warn_thresh
                        fault_tokens{end+1} = sprintf('2:IMBALANCE_WARN_peak=%.4f', amp_1x);
                        fprintf('[IMBALANCE WARN] peak=%.4f\n', amp_1x);
                    end
                end

                % ---- Build FAULTS string ----
                if isempty(fault_tokens)
                    last_faults_str = 'FAULTS:1:NORMAL';
                else
                    last_faults_str = sprintf('FAULTS:%s', strjoin(fault_tokens, ';'));
                end

                fprintf("Active faults: %s\n", last_faults_str);
            end
        end
    end

    % ---- Downsample for animation ----
    data_ds = data(1:downsample_factor:end);

    % ---- Build message ----
    if isempty(baseline_peak)
        peak_header = sprintf("PEAK:%.6f,0,0,0", last_peak_1x);
    else
        peak_header = sprintf("PEAK:%.6f,%.6f,%.6f,%.6f", ...
            last_peak_1x, baseline_peak, warn_thresh, alert_thresh);
    end

    sample_str = sprintf("%.6f,", data_ds(:));
    sample_str = extractBefore(sample_str, strlength(sample_str));

    msg = sprintf("%s|%s|%s", peak_header, last_faults_str, sample_str);
    writeline(server, msg);
end