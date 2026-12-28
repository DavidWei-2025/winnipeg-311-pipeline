@echo off
rem Daily run of the Winnipeg 311 pipeline, started by Windows Task Scheduler.
rem It activates the conda environment, runs the pipeline from the project root,
rem and appends everything printed (including the dbt output) to logs\task_output.log.

rem The Anaconda folder: run "conda info --base" in the Anaconda prompt to find it.
set "CONDA_BASE=D:\Programs\anaconda3"
set "CONDA_ENV=w311"

cd /d "%~dp0.."
if not exist logs mkdir logs

call "%CONDA_BASE%\Scripts\activate.bat" %CONDA_ENV%
if errorlevel 1 (
    echo %date% %time% Could not activate conda environment %CONDA_ENV% >> logs\task_output.log
    exit /b 1
)

echo ==== %date% %time% Scheduled run started >> logs\task_output.log
python -m pipeline.run >> logs\task_output.log 2>&1
set "RESULT=%ERRORLEVEL%"
echo ==== %date% %time% Scheduled run ended with exit code %RESULT% >> logs\task_output.log

exit /b %RESULT%
