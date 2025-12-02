clc; clear; close all;
 prnid= 1 ; gnsstype= "GPS"; % Global navigation satellite constellation type
 caCodeR1 = gnssCACode(prnid,gnsstype);
 caCodeR2 = generateCAcode(prnid)' ; 

function CAcode= generateCAcode(PRN)

 g2s = [ 5, 6, 7, 8, 17, 18, 139, 140, 141, 251, ...
 252, 254, 255, 256, 257, 258, 469, 470, 471, 472, ...
 473, 474, 509, 512, 513, 514, 515, 516, 859, 860, ...
 861, 862 ...
 145, 175, 52, 21, 237, 235, 886, 657, ...
 634, 762, 355, 1012, 176, 603, 130, 359, 595, 68, 386];

 %---Pick right shift for the given PRN number ---------------------------
g2shift = g2s(PRN);
 %---Generate G1 code ----------------------------------------------------
%---Initialize g1 output to speed up the function --
g1 = zeros(1, 1023);
 %---Load shift register --
reg = -1*ones(1, 10);

 %---Generate all G1 signal chips based on the G1 feedback polynomial ----
for i=1:1023
 g1(i) = reg(10);
 saveBit= reg(3)*reg(10);
 reg(2:10) = reg(1:9);
 reg(1) = saveBit;
end

%---Generate G2 code ----------------------------------------------------
%---Initialize g2 output to speed up the function --
g2 = zeros(1, 1023);
 %---Load shift register --
reg = -1*ones(1, 10);

 %---Generate all G2 signal chips based on the G2 feedback polynomial ----
for i=1:1023
 g2(i) = reg(10);
 saveBit= reg(2)*reg(3)*reg(6)*reg(8)*reg(9)*reg(10);
 reg(2:10) = reg(1:9);
 reg(1) = saveBit;
end

 %---Shift G2 code -------------------------------------------------------
%The idea: g2 = concatenate[ g2_right_part, g2_left_part ];
 g2 = [g2(1023-g2shift+1 : 1023), g2(1 : 1023-g2shift)];
 %---Form single sample C/A code by multiplying G1 and G2 ----------------
CAcode= -(g1 .* g2);
end

%% --- 1. 변수 초기화 및 코드 생성 로직 시작 ---
N = 1023; % C/A 코드 길이 (칩 수)
num_prns = 32; % GPS C/A 코드 개수 (SV#1 ~ #32)
L1CA = zeros(num_prns, N); % 모든 C/A 코드를 저장할 행렬 (32x1023)

for PRN = 1:num_prns
    L1CA(PRN, :) = generateCAcode(PRN);
end
disp('코드 생성 완료.');

%% --- 2. Balance Property 계산 및 시각화 ---
balance_property = zeros(1, num_prns);

for PRN = 1:num_prns
    num_ones = sum(L1CA(PRN, :) == 1);
    num_minus_ones = sum(L1CA(PRN, :) == -1);
    
    balance_property(PRN) = abs(num_ones - num_minus_ones);
end

figure('Name', 'Balance Property Plot');
plot(1:num_prns, balance_property, 'LineWidth', 2);

xlim([1 num_prns]);
ylim([0 2]); 

title('Balance Property of the GPS L1 C/A Candidate Codes');
xlabel('PRN Number');
ylabel('Balance Property');
grid on;

set(gcf, 'Position', [100, 100, 500, 400]);
%% --- 3. Auto Correlation Function (ACF) 계산 및 시각화 ---

acorr = NaN(num_prns, N); 
MSRdB_acorr0 = zeros(1, num_prns);

for ii = 1:num_prns
    % 주기적 상관: $IDFT( DFT(f) \cdot conj(DFT(f)) )$
    acorr0 = ifft(fft(L1CA(ii, :)) .* conj(fft(L1CA(ii, :))));
    acorr(ii, :) = acorr0;
 
    % MSRdB_acorr0 계산 (Max Sidelobe Ratio in dB)
    MSRdB_acorr0(ii)=10*log10(max((acorr0(:,2:end).^2)') ./ 1023^2);
end

% ACF 결과 중 PRN #1 ~ #9를 시각화합니다.
figure('Name', 'ACF Plot');
tiledlayout(3, 3, 'Padding', 'compact', 'TileSpacing', 'compact'); 

for i = 1:9
    nexttile;
    
    y = [acorr(i, 513:end) acorr(i, 1:512)];
    x = -511:511; 
    
    plot(x, y); 
    
    xlim([-511 511]);
    ylim([-100 N]);
    title(['ACF of GPS L1 CA PRN ', num2str(i)]);
    xlabel('chips');
    ylabel('Correlation');
    grid on;
end
sgtitle('C/A 코드의 주기적 자기상관 (ACF) - PRN #1 ~ #9');
set(gcf, 'Position', [100, 100, 800, 600]);


%% --- 4. Cross Correlation Function (CCF) 계산 및 시각화  ---

xIdx_CAcode = nchoosek(1:num_prns, 2); % 1부터 32까지에서 2개를 선택하는 모든 조합
num_pairs = size(xIdx_CAcode, 1);
xcorr = NaN(num_pairs, N); % CCF 결과를 저장할 행렬 (496x1023)
MSRdB_xcorr0 = zeros(1, num_pairs);

for ii = 1:num_pairs
    prn_f = xIdx_CAcode(ii, 1);
    prn_g = xIdx_CAcode(ii, 2);
    
    % 상호상관 계산
    xcorr0 = ifft(fft(L1CA(prn_f, :)) .* conj(fft(L1CA(prn_g, :))));
    xcorr(ii, :) = xcorr0;
    
    % MSRdB_xcorr0 계산 (Max Sidelobe Ratio in dB) 
    MSRdB_xcorr0(ii) = 10*log10(max((xcorr0.^2)) ./ 1023^2);
end

% CCF 결과 중 9쌍을 무작위로 시각화
figure('Name', 'CCF Plot');
tiledlayout(3, 3, 'Padding', 'compact', 'TileSpacing', 'compact');

% randperm(총 개수, 시각화할 개수)
idx = randperm(num_pairs, 9);

for i = 1:9
    nexttile;
    ii = idx(i);
    
    prn_f = xIdx_CAcode(ii, 1);
    prn_g = xIdx_CAcode(ii, 2);

    y = [xcorr(ii, 513:end) xcorr(ii, 1:512)];
    x = -511:511; 
    
    plot(x, y);
    xlim([-511 511]);
    ylim([-300 300]); % CCF의 최대치는 Gold Code 특성상 63 또는 64, 65입니다.
    title(['CCF of GPS L1 CA PRN ', num2str(prn_f), ' vs ', num2str(prn_g)]);
    xlabel('chips'); 
    ylabel('Correlation');
    grid on;
end
sgtitle('C/A 코드의 주기적 상호상관 (CCF) - 무작위 9쌍');
set(gcf, 'Position', [100, 100, 800, 600]);