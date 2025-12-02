%% =========================================================
%  PlutoSDR GPS C/A Tx 코드  (다른 PC에서 실행)
%  - Rx 코드와 파라미터 일치: PRN 15, fs = 3.41e6, fc = 2.41e9
%% =========================================================

%% 1. 파라미터 설정
prnid = 15;              % 사용할 PRN 번호 (Rx 코드와 동일)
NumNavDataBits = 200;    % 내비게이션 비트 수 (파형 길이 제어)

SampleRate = 3.41e6;     % [samples/sec]  (Rx와 동일)
bitDuration = 20e-3;     % [sec] 비트 당 시간 (예: 20 ms)

fc = 2.41e9;             % [Hz] RF 중심 주파수 (Rx와 동일)

%% 2. GPS C/A 코드 기반 베이스밴드 파형 생성

% PRN C/A 코드 (+1/-1 시퀀스)
cacode = 1 - 2*double(gnssCACode(prnid,"GPS"));   % 0→+1, 1→-1

% 한 비트 동안 들어가는 C/A 코드 블록 개수
numCACodeBlocks = NumNavDataBits * bitDuration * 1e3;  % [ms] 단위로 계산

% C/A 코드를 numCACodeBlocks 번 반복
caCodeBlocks = repmat(cacode(:), int64(numCACodeBlocks), 1);

% 칩을 10배 oversampling 해서 10.23 MHz로 맞춤
BBWaveform = 0 + 1j * repelem(caCodeBlocks, 10, 1);   % 복소 baseband

% 10.23 MHz → 3.41 MHz로 리샘플 (Rx 코드와 같은 방식)
[upfac, downfac] = rat(SampleRate/10.23e6);
upgcode = repelem(BBWaveform, upfac, 1);
gpsWaveform = upgcode(1:downfac:end);

% 출력 클리핑 방지용 정규화 (약간 여유 있게 0.8 배)
gpsWaveform = gpsWaveform ./ max(abs(gpsWaveform)) * 0.8;

% Pluto가 single형을 잘 쓰니 형 변환 (필수는 아니지만 권장)
gpsWaveform = complex(single(real(gpsWaveform)), single(imag(gpsWaveform)));
gpsWaveform = gpsWaveform(:);   % column vector 보장

%% 3. Pluto 송신기 설정

fs = SampleRate;  % 가독성용

tx = sdrtx("Pluto");
tx.CenterFrequency    = fc;   % RF 중심 주파수
tx.BasebandSampleRate = fs;   % 베이스밴드 샘플레이트
tx.Gain               = -10;  % dB, 필요시 세기 조정 (0, -20 등 바꿔가며 테스트)

% 고급 옵션 보고 싶으면 주석 해제
% tx.ShowAdvancedProperties = true;
% tx.FrequencyCorrection   = 0;   % ppm 보정 등 필요시 조정

%% 4. 파형 반복 송신 시작

% 이 줄을 실행하면, release(tx)를 할 때까지 gpsWaveform이 반복 송신됨
transmitRepeat(tx, gpsWaveform);

% === 송신을 멈추고 싶을 때는 커맨드 윈도우에서 ===
% >> release(tx)
