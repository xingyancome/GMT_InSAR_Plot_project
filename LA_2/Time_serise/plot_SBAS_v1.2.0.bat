@echo off
setlocal enabledelayedexpansion

REM ============================================================
:: Version 1.2.0 (2024-06-10 13:16)
:: This script is designed to batch plot all .tif files in the current directory as square maps with a size of 12cm x 12cm.
:: warning: The script will overwrite any existing .png files in the output_png folder.
:: It also generates standalone colorbars (horizontal and vertical) in the output_png folder.
:: It just works for GMT 6.3.0 and above, and has been tested on Windows 10/11 with GMT 6.3.0.
:: note: The script uses a global spatial mask to protect the zeros in Scene 1, and it automatically calculates the square region, d°m's'' labels, and exact scale bar based on the last .tif file in the directory.
:: Now it use for SBAS-InSAR time series, if you want to D-InSAR plot, please use other script.
REM ============================================================ 
:: Author: Wei Yu

:: This version can use the user-defined region, if you want to use the auto region, please set USE_MANUAL_REGION=0


:: ==============================================================================
:: 1. Core Parameters Configuration
:: ==============================================================================
set CPT_MIN=-0.10
set CPT_MAX=0.10
set CPT_INC=0.001
set CPT_STEP=0.05
set CPT_UNIT=Deformation (m)
set COLOR_MODEL=jet
set CPT_INV=-I
set DPI=300

:: Padding ratio around the image (0.08 = 8% white margin)
set PAD_RATIO=0.08

REM 2. Padding for the image (in cm) to avoid clipping at the edges(顺序：左边/右边/下边/上边)，默认标注轴为左和下的，所以短一些
set PADDING=0.1c/0.5c/0.1c/0.5c

:: 设置经纬度的字体大小，确保在 12cm x 12cm 的图上刻度标注清晰可读
set FONT_SIZE=14p

:: Scale bar position: BR (Bottom-Right), BL (Bottom-Left), TR (Top-Right), TL (Top-Left)
set SCALE_POS=BR
:: ==============================================================================

REM ==============================================================================
REM Region Control: 0 = auto (from all tif bounds), 1 = user-specified
REM warning: If you set USE_MANUAL_REGION=1, please ensure that the MANUAL_REGION is in the correct format: W/E/S/N (no spaces).
REM ==============================================================================
set USE_MANUAL_REGION=0
REM Manual region: W/E/S/N (only used when USE_MANUAL_REGION=1), 此处不能由空格！
set MANUAL_REGION=109.9/110.1/39.2/39.4

:: ==============================================================================

if not exist output_png mkdir output_png

:: 2. Find the last .tif file to create the global spatial mask (protects Scene 1 zeros)
for %%f in (*.tif) do set "LAST_TIF=%%f"
if not defined LAST_TIF (
    echo [ERROR] No .tif files found in current directory!
    pause
    exit /b
)

echo [1/4] Generating global spatial mask from !LAST_TIF! ...
gmt grdclip "!LAST_TIF!" -Si-1e-9/1e-9/NaN -Gtemp_bg.nc
gmt grdmath temp_bg.nc 0 MUL 1 ADD = master_mask.nc

REM 3. Extract bounds and calculate square region, d°m's'' labels, and exact scale bar

echo [2/4] Calculating square geographic bounds and custom dms annotations ...
if "%USE_MANUAL_REGION%"=="1" (
    REM 手动指定区域：直接用，不再全局计算正方形范围和刻度
    echo     -^> Using MANUAL region input: %MANUAL_REGION%
    for /f "tokens=1,2,3,4 delims=/" %%a in ("%MANUAL_REGION%") do (
        set W_RAW=%%a
        set E_RAW=%%b
        set S_RAW=%%c
        set N_RAW=%%d
    )
) else (
    for /f "tokens=2,3,4,5" %%a in ('gmt grdinfo temp_bg.nc -C') do (
        set W_RAW=%%a
        set E_RAW=%%b
        set S_RAW=%%c
        set N_RAW=%%d
    )
)

powershell -NoProfile -Command ^
    "$w=[double]'%W_RAW%'; $e=[double]'%E_RAW%'; $s=[double]'%S_RAW%'; $n=[double]'%N_RAW%';" ^
    "$pad=[double]'%PAD_RATIO%'; $pos='%SCALE_POS%';" ^
    "$lon_c=($w+$e)/2.0; $lat_c=($s+$n)/2.0;" ^
    "$cos_lat=[Math]::Cos($lat_c * [Math]::PI / 180.0);" ^
    "$dx=($e-$w)*$cos_lat; $dy=$n-$s;" ^
    "$max_span=[Math]::Max($dx, $dy) * (1.0 + 2.0*$pad);" ^
    "$half_lat=$max_span / 2.0; $half_lon=$max_span / (2.0 * $cos_lat);" ^
    "$w_sq=$lon_c - $half_lon; $e_sq=$lon_c + $half_lon;" ^
    "$s_sq=$lat_c - $half_lat; $n_sq=$lat_c + $half_lat;" ^
    "$reg=('{0:F6}/{1:F6}/{2:F6}/{3:F6}' -f $w_sq, $e_sq, $s_sq, $n_sq);" ^
    "Set-Content -Path 'auto_region.txt' -Value $reg -NoNewline -Encoding Ascii;" ^
    "$steps=@(1.0, 0.5, 0.25, 0.1666667, 0.0833333, 0.0333333, 0.0166667, 0.0083333);" ^
    "$step=0.5; foreach($st in $steps){ if(($max_span/$st) -ge 2.2){ $step=$st; break } };" ^
    "$fstep=$step/2.0;" ^
    "function fmt_dms($val, $dir){" ^
    "  $v=[Math]::Abs($val); $d=[int][Math]::Floor($v + 1e-7);" ^
    "  $m_full=($v - $d)*60.0; $m=[int][Math]::Floor($m_full + 1e-5);" ^
    "  $s=[int][Math]::Round(($m_full - $m)*60.0);" ^
    "  if($s -eq 60){ $s=0; $m+=1 }; if($m -eq 60){ $m=0; $d+=1 };" ^
    "  return ('{0}\260{1}@%%12%%\242@%%%%{2}@%%12%%\242\242@%%%%{3}' -f $d, $m, $s, $dir)" ^
    "};" ^
    "$x_lines=@(); $start_x=[Math]::Ceiling($w_sq/$fstep)*$fstep;" ^
    "for($x=$start_x; $x -le ($e_sq + 1e-7); $x+=$fstep){" ^
    "  $rem=[Math]::Abs($x/$step - [Math]::Round($x/$step));" ^
    "  if($rem -lt 1e-4){ $x_lines += ('{0:F6} a {1}' -f $x, (fmt_dms $x 'E')) }" ^
    "  else { $x_lines += ('{0:F6} f' -f $x) }" ^
    "}; Set-Content -Path 'x_custom.txt' -Value $x_lines -Encoding Ascii;" ^
    "$y_lines=@(); $start_y=[Math]::Ceiling($s_sq/$fstep)*$fstep;" ^
    "for($y=$start_y; $y -le ($n_sq + 1e-7); $y+=$fstep){" ^
    "  $rem=[Math]::Abs($y/$step - [Math]::Round($y/$step));" ^
    "  if($rem -lt 1e-4){ $y_lines += ('{0:F6} a {1}' -f $y, (fmt_dms $y 'N')) }" ^
    "  else { $y_lines += ('{0:F6} f' -f $y) }" ^
    "}; Set-Content -Path 'y_custom.txt' -Value $y_lines -Encoding Ascii;" ^
    "$km_total=$max_span * 111.195;" ^
    "$km_Target=$km_total * 0.20;" ^
    "$km_list=@(50, 30, 20, 10, 5, 2, 1);" ^
    "$km_bar=30; foreach($k in $km_list){ if($km_Target -ge ($k*0.75)){ $km_bar=$k; break } };" ^
    "$bar_cm=($km_bar / $km_total) * 12.0; $bar_h=0.35;" ^
    "if($pos -eq 'BR'){ $x2=10.7; $x1=$x2-$bar_cm; $y1=0.45; $y2=$y1+$bar_h }" ^
    "elseif($pos -eq 'BL'){ $x1=0.8; $x2=$x1+$bar_cm; $y1=0.45; $y2=$y1+$bar_h }" ^
    "elseif($pos -eq 'TR'){ $x2=10.7; $x1=$x2-$bar_cm; $y1=10.8; $y2=$y1+$bar_h }" ^
    "else { $x1=0.8; $x2=$x1+$bar_cm; $y1=10.8; $y2=$y1+$bar_h };" ^
    "$xc=($x1+$x2)/2.0; $yt=$y2+0.15; $x_km=$x2+0.12; $y_km=$y1+0.08;" ^
    "$box=@(('{0:F3} {1:F3}' -f $x1,$y1), ('{0:F3} {1:F3}' -f $x2,$y1), ('{0:F3} {1:F3}' -f $x2,$y2), ('{0:F3} {1:F3}' -f $x1,$y2), ('{0:F3} {1:F3}' -f $x1,$y1));" ^
    "Set-Content -Path 'scale_box.txt' -Value $box -Encoding Ascii;" ^
    "Set-Content -Path 'auto_scale.txt' -Value ('{0:F2} {1} {2:F2} {3:F3} {4:F3} {5:F3} {6:F3}' -f $km_total, $km_bar, $bar_cm, $xc, $yt, $x_km, $y_km) -NoNewline -Encoding Ascii;"

set /p AUTO_REGION=<auto_region.txt
for /f "tokens=1,2,3,4,5,6,7" %%a in (auto_scale.txt) do (
    set KM_TOTAL=%%a
    set BAR_KM=%%b
    set BAR_CM=%%c
    set XC=%%d
    set YT=%%e
    set X_KM=%%f
    set Y_KM=%%g
)
echo     -^> Square Region : -R%AUTO_REGION%
echo     -^> Ground Width  : %KM_TOTAL% Km
echo     -^> Scale Bar     : %BAR_KM% Km (exact width %BAR_CM% cm on 12cm map)

:: 4. Batch plot all .tif files as exact 12cm x 12cm square maps
echo [3/4] Batch plotting square time-series maps ...

REM 才是正经的注释，::是一个非法的标签，在外面没问题，但是在for内部会报错：The system cannot find the drive specified.需要注意！！
for %%f in (*.tif) do (
    set "tif=%%f"
    set "name=%%~nf"
    set "safe_name=!name:.=_!"
    echo     Plotting: !name! -^> output_png/!safe_name!.png

    gmt grdmath "!tif!" master_mask.nc MUL = temp_clean.nc
    REM I是让图像四周留白0.5cm，避免被裁切掉,
    REM gmt begin figname [png|pdf|jpg|svg|...][,其他格式（不能有空格）][I+m0.5c（左右下上）]
    gmt begin "output_png/!safe_name!" png E%DPI%,I+m%PADDING%
    REM 关键设置：使用 Standard 编码，让单引号 ' 保持绝对竖直向下，不变成弯逗号！经纬度的大小写字母 N/S/E/W 也会保持不变，避免被 GMT 6.0 自动转为小写 n/s/e/w
    REM 此处18p字体大小是经纬度的，为了让刻度标注和比例尺文字在 12cm x 12cm 的图上看起来清晰可读，Times-Bold 字体则保证了文字的粗细和可读性
        gmt set FONT_ANNOT_PRIMARY %FONT_SIZE%,Times-Bold,black 
        gmt set MAP_FRAME_TYPE plain
        gmt set MAP_FRAME_PEN 1.2p,black
        gmt set MAP_TICK_LENGTH_PRIMARY 5p/3p
        gmt set MAP_TICK_PEN_PRIMARY 1.2p,black
        gmt set MAP_ANNOT_OBLIQUE 32

        gmt makecpt -C%COLOR_MODEL% -T%CPT_MIN%/%CPT_MAX%/%CPT_INC% %CPT_INV% -Z

        gmt grdimage temp_clean.nc -R%AUTO_REGION% -JX12cd/12cd -Q

        gmt basemap -R%AUTO_REGION% -JX12cd/12cd -Bpxc"x_custom.txt" -Bpyc"y_custom.txt" -BWS
        gmt basemap -R%AUTO_REGION% -JX12cd/12cd -B0 -Bne

        REM -Gwhite 是为了让比例尺的背景是白色，避免被底图干扰，去掉是为了让比例尺的背景是透明的，和底图融为一体
        gmt plot scale_box.txt -R0/12/0/12 -JX12c/12c -W1.2p,black
        echo !XC! !YT! !BAR_KM! | gmt text -R0/12/0/12 -JX12c/12c -F+f12p,Times-Bold,black+jCB
        echo !X_KM! !Y_KM! Km | gmt text -R0/12/0/12 -JX12c/12c -F+f12p,Times-Bold,black+jLM
    gmt end
)

:: 5. Generate standalone high-res Colorbars (Horizontal & Vertical)
echo [4/4] Generating Standalone Colorbars ...
gmt begin "output_png/Standalone_Colorbar_H" png E%DPI%
    gmt set FONT_ANNOT_PRIMARY 18p,Times-Roman,black
    gmt set FONT_LABEL 18p,Times-Roman,black
    gmt set MAP_FRAME_PEN 1.2p,black
    gmt set MAP_TICK_PEN_PRIMARY 1.2p,black
    gmt makecpt -C%COLOR_MODEL% -T%CPT_MIN%/%CPT_MAX%/%CPT_INC% %CPT_INV% -Z
    gmt colorbar -Dx0c/0c+w10c/0.5c+h -Bxa%CPT_STEP%f -By+l"%CPT_UNIT%"
gmt end

gmt begin "output_png/Standalone_Colorbar_V" png E%DPI%
    gmt set FONT_ANNOT_PRIMARY 18p,Times-Roman,black
    gmt set FONT_LABEL 18p,Times-Roman,black
    gmt set MAP_FRAME_PEN 1.2p,black
    gmt set MAP_TICK_PEN_PRIMARY 1.2p,black
    gmt makecpt -C%COLOR_MODEL% -T%CPT_MIN%/%CPT_MAX%/%CPT_INC% %CPT_INV% -Z
    gmt colorbar -Dx0c/0c+w10c/0.5c -Bxa%CPT_STEP%f -By+l"%CPT_UNIT%"
gmt end

del temp_bg.nc master_mask.nc temp_clean.nc x_custom.txt y_custom.txt auto_region.txt auto_scale.txt scale_box.txt gmt.conf gmt.history 2>nul
echo All Done Check output_png folder.
pause

REM ============================================================
REM   - 手动模式下跳过从 tif 自动提取边界，直接以 MANUAL_REGION 为输入
REM   - 两种模式均统一由 PowerShell 计算正方形范围、dms 刻度与精确比例尺，
REM   - 保证图框、刻度、比例尺三者一致
REM   - 适用于局部放大出图：给一个小范围，图框聚焦该区域，细节更清晰
REM ============================================================
REM [修复] 手动分支打印未定义变量 AUTO_REGION 的问题
REM   - 改为打印 MANUAL_REGION 原始输入
REM
REM [修复] 重复打印 [2/4] 进度信息
REM   - 删除 else 分支中重复的 echo
REM
REM [修复] auto_scale.txt 无末尾换行导致 for /f 读不到最后一行
REM   - 去掉 -NoNewline，正常写入换行
REM   - 避免 KM_TOTAL / BAR_KM / XC / YT / X_KM / Y_KM 变量为空
REM
REM [修复] for 循环内百分号变量提前展开问题
REM   - 循环内统一使用 !VAR! 延迟展开
REM   - 规避管道子进程导致的 GMT 现代模式会话断裂
REM
REM [修复] :: 注释在 for 块内被误解析
REM   - 循环内注释统一改用 REM
REM
REM [说明] 全局掩膜 master_mask.nc 仍取自目录内最后一个 tif
REM   - 适用于 SBAS 时序同范围场景
REM   - 若多景有效区不一致，建议改为每景自掩膜
REM
REM [说明] 手动模式下 MANUAL_REGION 会被扩成正方形（含 PAD_RATIO 留白）
REM   - 与 -JX12cd/12cd 正方形图框匹配，避免拉伸
REM   - 若需更贴近原始矩形，可调小 PAD_RATIO
REM
REM [兼容] GMT 6.3.0 及以上，Windows 10/11 测试通过
REM ============================================================