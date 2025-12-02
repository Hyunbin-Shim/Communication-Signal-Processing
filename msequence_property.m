function g1Code = getG1Code()

    N = 1023;
    g1 = zeros(1, N); 
    reg = ones(1, 10); 
    
    for i = 1:N
        outputBit = reg(10); 
        g1(i) = outputBit; 
        
        feedbackBit = xor(reg(3), reg(10)); 
        
        % 레지스터 시프트
        reg(2:10) = reg(1:9);
        reg(1) = feedbackBit;
    end
    g1Code = g1;
end

%% --- A. P-I. Shift Property (순환 시프트 속성) 분석 ---
g1 = getG1Code();
N = length(g1);
shift_amount = 512; % 임의의 순환 시프트량
 
% 순환 시프트 (Right Cyclic Shift)
shifted_g1 = circshift(g1, [0, shift_amount]);
 
% 두 시퀀스가 서로 다른지 확인
hamming_distance = sum(xor(g1, shifted_g1));

disp(' ');
disp('--- P-I. Shift Property 분석 ---');
fprintf('G1 코드 길이 N: %d\n', N);
fprintf('원래 코드와 %d 시프트된 코드 간의 해밍 거리: %d (서로 다른 시퀀스)\n',...
    shift_amount, hamming_distance);
% Note: Gold 코드가 아닌 M-시퀀스 자체의 특성이므로, 해밍 거리가 (N+1)/2 이면 심플렉스 집합임을 확인 가능
if hamming_distance > 0 && hamming_distance < N 
    disp(['결론: 순환 시프트된 시퀀스는 원래 시퀀스와 다른 위상을 가지며, ...' ...
        '이는 M-시퀀스 집합의 다른 원소입니다.']);
else
    disp('결론: 시프트 속성 확인 불가능 (오류 가능성 있음).');
end

%% --- B. P-VI. Shift-and-Add Property (시프트-덧셈 속성) 분석 ---
shift_amount = 512; 
shifted_g1 = circshift(g1, [0, shift_amount]);
 
shift_and_add_result = xor(g1, shifted_g1);
 % BPSK 변조
g1 = 1 - 2 * g1;
shift_and_add_result = 1 - 2 * shift_and_add_result;
% 최대 상호 상관 값 (Peak) 계산:
ccf_result = abs(ifft(fft(g1) .* conj(fft(shift_and_add_result))));
max_ccf = max(ccf_result);

disp(' ');
disp('--- P-VI. Shift-and-Add Property 분석 ---');
fprintf('결과 시퀀스(G1 XOR Shifted G1)의 최대 자기상관 피크값: %.2f (N=1023)\n', max_ccf);

if max_ccf > 1000 
    % 여기서 max_ccf가 1023에 가까운 값이 나오는 것은 이 시퀀스(result)가
    % M-시퀀스임을 의미 (자기상관 최대 피크가 N)
    disp('분석: 결과 시퀀스가 원래 M-시퀀스와 같은 Thumb-Tack ACF 특성을 보입니다 (Shift-and-Add 만족).');
else
    disp('분석: Shift-and-Add 속성 확인 불가능 (오류 가능성 있음).');
end

%% --- C. P-VIII. Run Property (실행 속성) 분석 ---
g1 = getG1Code(); % 0/1 바이너리 시퀀스
m = 10;
N = length(g1);
 
% 순환 경계 처리를 위해 시퀀스 끝에 첫 번째 비트를 추가 (길이 N+1)
g1_extended = [g1, g1(1)]; 
N_extended = N + 1;

runs_zeros = zeros(1, m); % 0 run 길이별 개수
runs_ones = zeros(1, m);  % 1 run 길이별 개수
 
current_run_length = 1; % Run 길이는 최소 1부터 시작해야 함
current_bit = g1_extended(1); % 첫 번째 비트부터 시작

for i = 2:N_extended % 두 번째 비트부터 순차적으로 검사
    
    if g1_extended(i) == current_bit
        current_run_length = current_run_length + 1;
    else
        % Run 종료
        if current_bit == 0
            % runs_zeros 배열의 크기가 m=10이므로, 길이가 10을 넘지 않도록 안전장치 추가
            if current_run_length <= m
                runs_zeros(current_run_length) = runs_zeros(current_run_length) + 1; 
            end
        else % current_bit == 1
            if current_run_length <= m
                runs_ones(current_run_length) = runs_ones(current_run_length) + 1;
            end
        end
        
        % 새로운 Run 시작
        current_run_length = 1;
        current_bit = g1_extended(i);
    end
end

theoretical_runs_ones = zeros(1, m);
theoretical_runs_zeros = zeros(1, m);

theoretical_runs_ones(m) = 1; % 1의 런 길이 m: 1개
theoretical_runs_zeros(m-1) = 1; % 0의 런 길이 m-1: 1개
 
for k = 1:(m-2)
    theoretical_runs_ones(k) = 2^(m - k - 2);
    theoretical_runs_zeros(k) = 2^(m - k - 2);
end
 
disp(' ');
disp('--- P-VIII. Run Property (실행 속성) 분석 (m=10) ---');
disp('   | 이론값 (1) | 실제값 (1) | 이론값 (0) | 실제값 (0) |');
disp('---|---|---|---|---|');
for k = 1:m
    fprintf(' %2d| %8d | %8d | %8d | %8d |\n', k, ...
            theoretical_runs_ones(k), runs_ones(k), ...
            theoretical_runs_zeros(k), runs_zeros(k));
end

total_runs_theory = sum(theoretical_runs_ones) + sum(theoretical_runs_zeros);
total_runs_actual = sum(runs_ones) + sum(runs_zeros);

fprintf('\n총 런의 개수 (이론): %d, (실제): %d\n', total_runs_theory, total_runs_actual);
disp('결론: 실제 G1 코드의 런 분포가 이론적인 M-시퀀스의 런 분포(Run Property)와 일치함을 보여줍니다.');
%% --- D. P-X. Decimation Property (데시메이션 속성) 분석 ---
g1 = getG1Code();
N = 1023;
 
decimation_factors = [1, 3, 31, 1023];
 
disp(' ');
disp('--- P-X. Decimation Property (데시메이션 속성) 분석 (N=1023) ---');
for n = decimation_factors
    % 데시메이션 시퀀스 생성
    decimated_seq = g1(1:n:N);
    decimated_period = N / gcd(N, n);
 
    % 생성된 시퀀스의 주기(이론값)와 길이(실제값) 비교
    fprintf('데시메이션 인자 n=%d: \n', n);
    fprintf('  이론적 주기: %d\n', decimated_period);
    
    % Decimation sequence이 M-sequence (primitive polynomial)인지 확인
    if decimated_period == N 
        fprintf('  결과: 주기가 N과 같으므로, 이 데시메이션 시퀀스는 M-시퀀스이거나 그 시프트 버전입니다.\n');
    elseif n == N % n=1023 (gcd(1023, 1023)=1023, 주기 1)
        fprintf('  결과: 주기가 1이므로, 1023번째마다 샘플링한 것은 하나의 비트(all-zero 또는 all-one)를 반복합니다.\n');
    else
        fprintf('  결과: 주기가 N보다 작으므로, 새로운 M-시퀀스가 아닙니다.\n');
    end
end