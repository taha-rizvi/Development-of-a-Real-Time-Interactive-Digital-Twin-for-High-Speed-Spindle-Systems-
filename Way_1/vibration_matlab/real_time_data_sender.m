clear;
clc;

server = tcpserver("0.0.0.0",5000);

disp("Waiting for Unity connection...");

while ~server.Connected
    pause(0.1);
end

disp("Unity Connected");
d = daq("ni");

d.Rate = 25600;

ch = addinput(d,...
    "cDAQ1Mod1",...
    "ai2",...
    "Accelerometer");

ch.Sensitivity = 0.009697;
chunk_duration = 0.05;
downsample_factor = 400;    % 25600 -> 64 Hz

while true

    data = read( ...
        d, ...
        seconds(chunk_duration), ...
        "OutputFormat", "Matrix");
    disp(size(data))
    disp(class(data))
    % Downsample
    data_ds = data(1:downsample_factor:end);
    fprintf("Raw samples: %d\n", length(data));
    fprintf("Downsampled samples: %d\n", length(data_ds));
    disp(data_ds(1:min(10,end)))
    % Convert to CSV string
    msg = sprintf("%.6f,", data_ds(:));

    msg = extractBefore(msg, strlength(msg));

    fprintf("Sending [%s]\n", msg);

    writeline(server, msg);
end