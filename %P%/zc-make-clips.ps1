# 生成 App 内置的离线语音(电脑上 Windows 自带的中文语音 Huihui),16k / 16bit / 单声道 wav,44 字节文件头。
# 用途:手机上的系统语音合成和电脑语音服务都用不了时,App 还能放出这两句(见 common/SpeechPlayer.ets 的 fetchClip)。
# 用法: powershell -NoProfile -ExecutionPolicy Bypass -File zc-make-clips.ps1
Add-Type -AssemblyName System.Speech
$out = 'D:\www\com\yian\entry\src\main\resources\rawfile'
$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(16000, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)
$clips = [ordered]@{
  'voice_remind.wav'    = '该吃药了，请按时服药，吃完记得在手机上点已吃药。'
  'voice_all_taken.wav' = '今天的药都吃完了，真棒。'
}
foreach ($name in $clips.Keys) {
  $s = New-Object System.Speech.Synthesis.SpeechSynthesizer
  $s.SelectVoice('Microsoft Huihui Desktop')
  $s.Rate = -1
  $s.Volume = 100
  $path = Join-Path $out $name
  $s.SetOutputToWaveFile($path, $fmt)
  $s.Speak($clips[$name])
  $s.Dispose()
  Write-Output ("{0}  {1} bytes" -f $path, (Get-Item $path).Length)
}
