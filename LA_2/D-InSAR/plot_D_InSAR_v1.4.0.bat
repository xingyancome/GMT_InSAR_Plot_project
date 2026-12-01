@echo off
setlocal enabledelayedexpansion

REM Lock the current script's directory to prevent issues with absolute paths
REM cd /d "%~dp0"

REM If a parameter is provided, use it as the input tif file pattern
REM If a third parameter is provided, use it as the DEM file path
REM For example: plot_D_InSAR_v1.4.0.bat "（F:\Data\DInSAR\ 前面是你的tif的路径，后面的通配符要加上的否则会错误）*.tif" "F:\Data\Output" "F:\Data\DEM\srtm_30m.tif"  (attantion: the first parameter is the input tif pattern, the second parameter is the output directory, the dir must be absolute path)
if not "%~1"=="" set "INPUT_TIF_PATTERN=%~1"

if not "%~2"=="" set "OUTPUT_DIR=%~2"

if not "%~3"=="" set "DEM_FILE=%~3"

REM ============================================================
:: Version 1.4.0_DInSAR (2026-12-01)
:: This script is designed to batch plot D-InSAR results in the current directory.
:: Note: Each image generates its own spatial mask to protect zeros/NoData.
:: The script will automatically calculate the global square bounds based on the first .tif file.
:: Now it uses the first .tif file to calculate the global square bounds automatically.
:: New function added: 
:: 1. Can support user-specified manual bounds for local zooming.
:: 2. Can support user-specified DEM file for hillshade background.
:: 3. Can support user-specified output directory for saving results.
:: 4. Can support user-specified input tif pattern for batch processing.
REM ============================================================ 
:: Author: Wei Yu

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

REM 2. Padding for the image (in cm) to avoid clipping at the edges(顺序：左边/右边/下边/上边)
set PADDING=0.1c/0.5c/0.1c/0.5c

:: 设置经纬度的字体大小
set FONT_SIZE=14p

:: Scale bar position: BR (Bottom-Right), BL (Bottom-Left), TR (Top-Right), TL (Top-Left)
set SCALE_POS=BR
:: ==============================================================================

REM ==============================================================================
REM Region Control: 0 = auto (from first tif bounds), 1 = user-specified
REM warning: If you set USE_MANUAL_REGION=1, please ensure that the MANUAL_REGION is in the correct format: W/E/S/N (no spaces).
REM ==============================================================================
set USE_MANUAL_REGION=1
REM Manual region: W/E/S/N (only used when USE_MANUAL_REGION=1), 此处不能有空格！
REM 针对你的 D-InSAR 数据，如果需要手动指定局部放大范围，可以在这里填，例如：109.5/110.0/38.5/39.0
set MANUAL_REGION=109.9/110.1/39.1/39.3

:: ==============================================================================
:: [新增] 路径配置
:: ==============================================================================
REM 输入数据路径：默认为当前目录的 *.tif，你也可以指定某个特定文件夹，例如：F:\Data\DInSAR\*.tif
if "%~1"=="" (
    set INPUT_TIF_PATTERN=*.tif
) else (
    set INPUT_TIF_PATTERN=%~1
)

REM DEM 底图路径：如果不需要底图，直接留空即可（set DEM_FILE=）
REM 如果需要，填绝对路径，例如：F:\Data\DEM\srtm_30m.tif
if "%~3"=="" (
    REM 如果没有提供第三个参数，则使用默认不需要底图
    set "DEM_FILE="
) else (
    REM 如果提供了第三个参数，则使用该参数作为 DEM 文件路径
    set "DEM_FILE=%~3"
)

REM 输出文件夹路径：默认为当前目录下的 output_png
if "%~2"=="" (
    set "OUT_DIR=output_png"
) else (
    set "OUT_DIR=%~2"
)
:: ==============================================================================

REM 设置图层透明度（0-100），0=完全透明，100=完全不透明
set DEM_LAYER_TRANSPARENCY=0
set DINSAR_LAYER_TRANSPARENCY=15


if not exist "%OUT_DIR%" mkdir "%OUT_DIR%"

:: 2. Find the first .tif file to create the global region and bounds
set "FIRST_TIF="
for %%f in (%INPUT_TIF_PATTERN%) do (
    if not defined FIRST_TIF set "FIRST_TIF=%%f"
)
if not defined FIRST_TIF (
    echo [ERROR] No .tif files found in current directory!
    pause
    exit /b
)

REM 3. Extract bounds and calculate square region, d°m's'' labels, and exact scale bar
echo [1/3] Calculating square geographic bounds and custom dms annotations ...
if "%USE_MANUAL_REGION%"=="1" (
    echo     -^> Using MANUAL region input: %MANUAL_REGION%
    for /f "tokens=1,2,3,4 delims=/" %%a in ("%MANUAL_REGION%") do (
        set W_RAW=%%a
        set E_RAW=%%b
        set S_RAW=%%c
        set N_RAW=%%d
    )
) else (
    echo     -^> Using AUTO region extracted from: !FIRST_TIF!
    for /f "tokens=2,3,4,5" %%a in ('gmt grdinfo "!FIRST_TIF!" -C') do (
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

:: =======================================================
:: 自动准备 DEM 底图（山体阴影）
:: =======================================================

set "HAS_DEM=0"

if defined DEM_FILE if exist "%DEM_FILE%" (
    echo     -^> DEM detected: Extracting and generating hillshade ...
    REM 裁切 DEM 到当前自动计算出的正方形范围内
    gmt grdcut "%DEM_FILE%" -R%AUTO_REGION% -Gdem_cut.nc
    REM 生成山体阴影（-A315：光源西北；-Ne0.6：阴影强度柔和）
    gmt grdgradient dem_cut.nc -A315 -Ne0.6 -Gdem_intensity.nc
    set "HAS_DEM=1"
) else (
    echo     -^> No DEM found. Plotting without hillshade.
)
:: =======================================================


:: 4. Batch plot all .tif files as exact 12cm x 12cm square maps
echo [2/3] Batch plotting D-InSAR maps (processing NoData per image) ...

for %%f in (%INPUT_TIF_PATTERN%) do (
    set "tif=%%f"
    set "name=%%~nf"
    set "safe_name=!name:.=_!"
    echo     Plotting: !name! -^> %OUT_DIR%/!safe_name!.png

    REM =======================================================
    REM 【核心逻辑】：逐景提取并替换 0 值为 NaN，保护各自的有效数据
    REM =======================================================
    gmt grdclip "!tif!" -Si-1e-9/1e-9/NaN -Gtemp_clean.nc

    gmt begin "%OUT_DIR%/!safe_name!" png E%DPI%,I+m%PADDING%
        gmt set FONT_ANNOT_PRIMARY %FONT_SIZE%,Times-Bold,black 
        gmt set MAP_FRAME_TYPE plain
        gmt set MAP_FRAME_PEN 1.2p,black
        gmt set MAP_TICK_LENGTH_PRIMARY 5p/3p
        gmt set MAP_TICK_PEN_PRIMARY 1.2p,black
        gmt set MAP_ANNOT_OBLIQUE 32
        
        REM =======================================================
        REM 第一层：底层 DEM 山体阴影（如果存在 DEM 且成功提取）
        REM =======================================================
        if "!HAS_DEM!"=="1" (
            REM 画一层灰度地形，透明度 40% (-t40)，让它作为底色垫在最下面
            gmt grdimage dem_cut.nc -R%AUTO_REGION% -JX12cd/12cd -Idem_intensity.nc -Cgray -t%DEM_LAYER_TRANSPARENCY%
        )

        gmt makecpt -C%COLOR_MODEL% -T%CPT_MIN%/%CPT_MAX%/%CPT_INC% %CPT_INV% -Z

        gmt grdimage temp_clean.nc -R%AUTO_REGION% -JX12cd/12cd -Q -t%DINSAR_LAYER_TRANSPARENCY%

        gmt basemap -R%AUTO_REGION% -JX12cd/12cd -Bpxc"x_custom.txt" -Bpyc"y_custom.txt" -BWS
        gmt basemap -R%AUTO_REGION% -JX12cd/12cd -B0 -Bne

        REM -Gwhite 去掉后比例尺背景透明
        gmt plot scale_box.txt -R0/12/0/12 -JX12c/12c -W1.2p,black

        REM 使用临时文件代替管道符，避免破坏 for 循环结构
        echo !XC! !YT! !BAR_KM!> tmp_scale_text.txt
        gmt text tmp_scale_text.txt -R0/12/0/12 -JX12c/12c -F+f12p,Times-Bold,black+jCB
        del tmp_scale_text.txt
        echo !X_KM! !Y_KM! Km> tmp_scale_km.txt
        gmt text tmp_scale_km.txt -R0/12/0/12 -JX12c/12c -F+f12p,Times-Bold,black+jLM
        del tmp_scale_km.txt
    gmt end
)

:: 5. Generate standalone high-res Colorbars (Horizontal & Vertical)
echo [3/3] Generating Standalone Colorbars ...
gmt begin "%OUT_DIR%/Standalone_Colorbar_H" png E%DPI%
    gmt set FONT_ANNOT_PRIMARY 18p,Times-Roman,black
    gmt set FONT_LABEL 18p,Times-Roman,black
    gmt set MAP_FRAME_PEN 1.2p,black
    gmt set MAP_TICK_PEN_PRIMARY 1.2p,black
    gmt makecpt -C%COLOR_MODEL% -T%CPT_MIN%/%CPT_MAX%/%CPT_INC% %CPT_INV% -Z
    gmt colorbar -Dx0c/0c+w10c/0.5c+h -Bxa%CPT_STEP%f -By+l"%CPT_UNIT%"
gmt end

gmt begin "%OUT_DIR%/Standalone_Colorbar_V" png E%DPI%
    gmt set FONT_ANNOT_PRIMARY 18p,Times-Roman,black
    gmt set FONT_LABEL 18p,Times-Roman,black
    gmt set MAP_FRAME_PEN 1.2p,black
    gmt set MAP_TICK_PEN_PRIMARY 1.2p,black
    gmt makecpt -C%COLOR_MODEL% -T%CPT_MIN%/%CPT_MAX%/%CPT_INC% %CPT_INV% -Z
    gmt colorbar -Dx0c/0c+w10c/0.5c -Bxa%CPT_STEP%f -By+l"%CPT_UNIT%"
gmt end

del temp_clean.nc dem_cut.nc dem_intensity.nc x_custom.txt y_custom.txt auto_region.txt auto_scale.txt scale_box.txt gmt.conf gmt.history 2>nul
echo All Done Check output_png folder.
pause