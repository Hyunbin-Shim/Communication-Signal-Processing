%% 1. Configure Simulation Parameters (시뮬레이션 파라미터 설정)
% 

% Visualization Flag
ShowVisualizations = true;

% Transmitter Configuration
% Specify the number of GPS satellites in the waveform.
numSat = 4;

% Specify the pseudorandom noise (PRN) identification numbers (ID)
PRNIDs = [19; 4; 8; 11];

% Set this value to control the number of navigation data bits in the generated waveform
NumNavDataBits = 200;

% Set the bit starting index of the navigation data
NavDataBitStartIndex = 1321;

% Set the sample rate at which to transmit GPS waveform (samples/sec)
SampleRate = 3.41e6; 

% Set the signal-delay values (Number of C/A code chips delay)
sigdelay = [100; 900; 200; 500]; 

% Initialize peak Doppler shift (Hz) and Doppler rate (Hz/sec) for each satellite
peakDoppler = [1000; 9000; 5000; 10000];
dopplerRate = [50e3; 100; 200; 500];

% Receiver Configuration (Noise Bandwidth in Hz)
PLLNoiseBandwidth = 15; 
FLLNoiseBandwidth = 1; 
DLLNoiseBandwidth = 0.5;

% Set the DLL and PLL integration time (seconds)
IntegrationTime = 1e-3; 


%% 2. Generate GPS Waveform (GPS 파형 생성)
% 

% Set the number of extra navigation data bits for delay modeling
numBitsForDelay = 1;

% Initialize output waveform
resultsig = 0;

% Generate waveform from each satellite
for isat = 1:numSat
    % Create the legacy navigation (LNAV) configuration object
    lnavConfig = HelperGPSNavigationConfig("SignalType","LNAV","PRNID",PRNIDs(isat));
    
    % Generate the navigation data bits from the configuration object
    lnavData = HelperGPSNAVDataEncode(lnavConfig);
    
    % Configure the GPS waveform generation properties
    t = lnavConfig.HOWTOW * 6; % First get the initial time
    
    bitDuration = 20e-3; % In sec
    pCodeRate = 10.23e6; % In Hz
    numPChipsPerNavBit = bitDuration * pCodeRate;
    
    navdatalen = length(lnavData);
    offsetTime = mod(NavDataBitStartIndex - 301, navdatalen) * bitDuration;
    inittime = t + offsetTime;
    
    % To model delay, get one extra navigation bit from the previous bit
    navBitIndices = mod(NavDataBitStartIndex + (-1*numBitsForDelay:(NumNavDataBits-1)), navdatalen);
    navBitIndices(navBitIndices == 0) = navdatalen;
    navbits = lnavData(navBitIndices);
    navdata = 1 - 2*navbits;
    upSampledNavData = repelem(navdata, numPChipsPerNavBit, 1);
    
    % Generate P-code
    pgen = gpsPCode("PRNID", PRNIDs(isat), "InitialTime", inittime, ...
        "OutputCodeLength", (NumNavDataBits + numBitsForDelay) * numPChipsPerNavBit);
    pcode = 1 - 2 * double(pgen());
    
    % Reduce the power of the I-branch signal by 3 dB (P-code)
    isig = pcode / sqrt(2);
    
    % Generate C/A code
    cacode = 1 - 2 * double(gnssCACode(PRNIDs(isat), "GPS"));
    numCACodeBlocks = (NumNavDataBits + numBitsForDelay) * bitDuration * 1e3;
    caCodeBlocks = repmat(cacode(:), int64(numCACodeBlocks), 1);
    
    % Because C/A code is 10 times slower than P-code, repeat each sample 10 times
    qsig = repelem(caCodeBlocks, 10, 1);
    
    % Generate the baseband waveform
    gpsBBWaveform = (isig + 1j*qsig) .* upSampledNavData;
    
    % Initialize the number of samples per bit
    numSamplesPerBit = SampleRate * bitDuration;
    
    % Introduce Doppler
    numSamplesGPSBB = length(gpsBBWaveform);
    sampleIndices = (0:(numSamplesGPSBB-1));
    ph = sin(dopplerRate(isat) * sampleIndices / (peakDoppler(isat) * 10.23e6));
    phase = 2*pi*(peakDoppler(isat)^2)/dopplerRate(isat) * ph;
    bbwave = gpsBBWaveform(:) .* exp(1j * phase(:));
    
    % Rate match the generated signal to the radio sample rate
    [upfac, downfac] = rat(SampleRate / 10.23e6);
    upgcode = repelem(bbwave, upfac, 1);
    gpsWaveform = upgcode(1:downfac:end);
    
    % Get the number of samples for delay
    caCodeRate = 1.023e6;
    numDelaySamples = floor(sigdelay(isat) * SampleRate / caCodeRate);
    
    % Add delay and trim signal
    delayedSig = gpsWaveform(numSamplesPerBit - numDelaySamples + 1 : end);
    delayedSig = delayedSig(1:end-numDelaySamples);
    
    % Sum into composite signal
    resultsig = resultsig + delayedSig;
end


%% 3. Configure PlutoSDR and Transmit/Receive (PlutoSDR 설정 및 송수신)
% 

% Configure Pluto radio transmitter
fs = SampleRate;
fc = 2.41e9; % Center frequency for transmission and reception (2.41 GHz)

tx = sdrtx('Pluto');
tx.CenterFrequency = fc;
tx.BasebandSampleRate = fs;
tx.Gain = -33;

% Start Transmission
disp('Starting Transmission...');
transmitRepeat(tx, resultsig);

% Configure Pluto radio receiver
rx = sdrrx('Pluto');
rx.CenterFrequency = fc;
rx.BasebandSampleRate = fs;
rx.SamplesPerFrame = 102300;
rx.OutputDataType = 'single';

recordDuration = 0.7; % Time duration for receiving data (seconds)
rxwaveform = [];
ovrflw_Cnt = 0;

% Count number of overflows to check discontinuities
loopCnt = round(recordDuration / (rx.SamplesPerFrame / fs));

disp('Starting Reception...');
for i = 1:loopCnt
    [y1, ~, of] = rx();
    ovrflw_Cnt = of + ovrflw_Cnt;
    rxwaveform = [rxwaveform; y1];
end

% Stop hardware
release(tx);
release(rx);
disp('Transmission and Reception Completed.');


%% 4. Acquisition and Tracking (신호 획득 및 추적)
% 

% Initialize gnssSignalAcquirer
initialsync = gnssSignalAcquirer;
initialsync.SampleRate = SampleRate;
% Default properties:
% initialsync.FrequencyRange = [-10000 10000];
% initialsync.FrequencyResolution = 500;

% Prepare for buffering
numSamples = ceil(SampleRate * IntegrationTime);
[allRxInput, prevSamples] = buffer(rxwaveform, numSamples);
nFrames = size(allRxInput, 2);
numdetectsat = 0;
PRNIDsToSearch = 1:32;

disp('Starting Acquisition and Tracking...');

for iBuffer = 1:nFrames
    bufferWave = allRxInput(:, iBuffer);
    
    % --- ACQUISITION STEP (First Frame Only) ---
    if iBuffer == 1
        % Assume hot start, perform acquisition once
        numSamplesForInitSync = SampleRate * 1e-3; % 1 ms
        [y, corrval] = initialsync(bufferWave(1:numSamplesForInitSync), 1:32);
        
        % Extract detected satellite info
        PRNIDsToSearch = (y(y(:,4).IsDetected, 1).PRNID).';
        doppleroffsets = (y(y(:,4).IsDetected, 2).FrequencyOffset).';
        codephoffsets = (y(y(:,4).IsDetected, 3).CodePhaseOffset).';
        
        numdetectsat = length(PRNIDsToSearch);
        disp(['The detected satellite PRN IDs: ' num2str(PRNIDsToSearch)]);
                
        if (numdetectsat ~= 0) && (ShowVisualizations == 1)
            for idx = 1:numdetectsat
                figure; % 매 PRN마다 새로운 Figure 생성
                mesh(initialsync.FrequencyRange(1):initialsync.FrequencyResolution: ...
                    initialsync.FrequencyRange(2), 0:size(corrval,1)-1, corrval(:,:,idx));
                xlabel("Doppler Offset");
                ylabel("Code Phase Offset");
                zlabel("Correlation");
                title("Correlation Plot for PRN ID: " + PRNIDsToSearch(idx));
            end
        end


        
        % Initialize Storage Variables
        accuph = zeros(nFrames, numdetectsat);
        accufqy = zeros(nFrames, numdetectsat);
        accufqyerr = zeros(nFrames, numdetectsat);
        accupherr = zeros(nFrames, numdetectsat);
        accuintegwave = zeros(nFrames, numdetectsat);
        accudelay = zeros(nFrames, numdetectsat);
        accudelayerr = zeros(nFrames, numdetectsat);
        
        % Initialize Tracker
        carrierCodeTrack = gnssSignalTracker;
        carrierCodeTrack.SampleRate = SampleRate;
        carrierCodeTrack.IntermediateFrequency = 0;
        carrierCodeTrack.PLLNoiseBandwidth = PLLNoiseBandwidth;
        carrierCodeTrack.FLLNoiseBandwidth = FLLNoiseBandwidth;
        carrierCodeTrack.DLLNoiseBandwidth = DLLNoiseBandwidth;
        carrierCodeTrack.IntegrationTime = IntegrationTime;
        carrierCodeTrack.PRNID = PRNIDsToSearch;
        carrierCodeTrack.InitialFrequencyOffset = doppleroffsets;
        carrierCodeTrack.InitialCodePhaseOffset = codephoffsets;
    end
    
    % --- TRACKING STEP ---
    [integwave, trackInfo] = carrierCodeTrack(bufferWave);
    
    % Accumulate results
    accuintegwave(iBuffer, :) = integwave;
    accufqyerr(iBuffer, :) = trackInfo.FrequencyError;
    accufqy(iBuffer, :) = trackInfo.FrequencyEstimate;
    accupherr(iBuffer, :) = trackInfo.PhaseError;
    accuph(iBuffer, :) = trackInfo.PhaseEstimate;
    accudelayerr(iBuffer, :) = trackInfo.DelayError;
    accudelay(iBuffer, :) = trackInfo.DelayEstimate;
    
end

% Result for further processing
trackedSignal = accuintegwave;
disp('Processing Complete.');

if ShowVisualizations == 1
    for isat = 1:numdetectsat
        groupTitle = ['Tracking Loop Results for Satellite PRN ID: ', num2str(PRNIDsToSearch(isat))];

        % --- FLL / Frequency plots ---
        figure;
        subplot(2,1,1); 
        plot(accufqyerr(:,isat));
        xlabel('Milliseconds'); ylabel('Frequency Error'); title('Frequency Discriminator Output');
        subplot(2,1,2); 
        plot(accufqy(:,isat));
        xlabel('Milliseconds'); ylabel('Estimated Frequency Offset'); title('FLL Output');
        sgtitle(['FLL ' groupTitle]);

        % --- PLL / Phase plots ---
        figure;
        subplot(2,1,1);
        plot(accupherr(:,isat));
        xlabel('Milliseconds'); ylabel('Phase Error'); title('Phase Discriminator Output');
        subplot(2,1,2);
        plot(accuph(:,isat));
        xlabel('Milliseconds'); ylabel('Estimated Phase'); title('PLL Output');
        sgtitle(['PLL ' groupTitle]);

        % --- DLL / Delay plots ---
        figure;
        subplot(2,1,1);
        plot(accudelayerr(:,isat));
        xlabel('Milliseconds'); ylabel('Delay Error'); title('Delay Discriminator Output');
        subplot(2,1,2);
        plot(accudelay(:,isat));
        xlabel('Milliseconds'); ylabel('Estimated Delay');
        title('DLL output in the units of number of C/A-code chips');
        sgtitle(['DLL ' groupTitle]);
    end
end

if ShowVisualizations == 1
rxconstellation = comm.ConstellationDiagram(1,"ShowReferenceConstellation",false);
demodsamples = accuintegwave(301:end,:)/rms(accuintegwave(:));
if ~isempty(demodsamples)
rxconstellation(demodsamples(:));
end % end if ~isempty(demodsamples)
end % end if ShowVisualizations == 1
