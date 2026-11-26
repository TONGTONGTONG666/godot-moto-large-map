from pathlib import Path
import numpy as np,subprocess,wave,json
from scipy import signal
root=Path('assets/audio'); records=[]
for name,fn,start,length,anchor in [('twin_idle','090912-001.mp3',2,1.6,1400),('twin_rev','090912-003.mp3',5.4,.8,4200),('four_idle','090912-022.mp3',2,1.4,1400),('four_rev','090912-022.mp3',9,1.2,4800),('single_idle','090913-008.mp3',4,1.4,1400),('single_rev','090913-008.mp3',10.5,.7,4200)]:
 raw=subprocess.check_output(['ffmpeg','-v','quiet','-i',str(root/'source'/fn),'-ac','1','-ar','44100','-f','f32le','-'])
 x=np.frombuffer(raw,dtype='<f4')[int(start*44100):int((start+length)*44100)].astype(float)
 x=signal.sosfiltfilt(signal.butter(2,[35,6500],btype='bandpass',fs=44100,output='sos'),x);x-=x.mean()
 n=3528; w=np.linspace(0,1,n);x=np.concatenate([x[n:-n],x[-n:]*(1-w)+x[:n]*w]);x*=min(.24/np.sqrt(np.mean(x*x)),.86/np.max(np.abs(x)))
 with wave.open(str(root/(name+'.wav')),'wb') as f:f.setnchannels(1);f.setsampwidth(2);f.setframerate(44100);f.writeframes((x*32767).astype('<i2').tobytes())
 records.append(dict(output=name+'.wav',source=fn,start=start,duration=length,nominal_rpm=anchor,peak=float(np.max(np.abs(x))),rms=float(np.sqrt(np.mean(x*x)))))
(root/'processing.json').write_text(json.dumps(records,indent=2),encoding='utf8')
(root/'ATTRIBUTION.txt').write_text('''Motorcycle field recordings: dklon, "Engines - Startup, Idle & Rev" (2016).
Source: https://opengameart.org/content/engines-startup-idle-rev
Original archive: https://opengameart.org/sites/default/files/Startup%2C%20Idle%20%26%20Rev.zip
License: Creative Commons Attribution-ShareAlike 3.0 Unported
https://creativecommons.org/licenses/by-sa/3.0/
https://creativecommons.org/licenses/by-sa/3.0/legalcode

Changes by this project: excerpted, mono 44.1 kHz, filtered, normalized and crossfaded into looping WAV samples. See processing.json for exact excerpts.
Derived WAV audio files are distributed under CC BY-SA 3.0. Original recordings retained in source/.
No endorsement by dklon is implied. Actual vehicle models/cylinders/RPM were not supplied by the author. The filenames single/twin/four denote artistic sound presets only; playback RPM anchors are estimates, not measured calibration. Four bike profiles are fictional.
''',encoding='utf8')
