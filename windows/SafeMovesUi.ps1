# FLOW. Explicit manual file moves. All writes are handled by the bounded C# engine.
function Show-FlowSafeMoves {
    param([Windows.Forms.Form]$Owner)
    if(-not ('Flow.SafeMoves' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'SafeMoves.cs') -ErrorAction Stop}
    $w=New-Object Windows.Forms.Form;$w.Text='FLOW. / Безопасные операции';$w.StartPosition='CenterParent';$w.Size=New-Object Drawing.Size(1120,760);$w.MinimumSize=New-Object Drawing.Size(900,620);$w.BackColor=$bg;$w.ForeColor=$fg;$w.Font=New-Object Drawing.Font('Segoe UI',10)
    $layout=New-Object Windows.Forms.TableLayoutPanel;$layout.Dock='Fill';$layout.Padding=New-Object Windows.Forms.Padding(12);$layout.RowCount=7;$layout.ColumnCount=1
    [void]$layout.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    foreach($height in @(57,44,44,44,44)){[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height)))}
    [void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)));[void]$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',42)));$w.Controls.Add($layout)
    $help=New-Label 'Ручной выбор 1–100 обычных файлов из одной папки (до 64 МиБ на файл, 256 МиБ суммарно). Сортировка и карантин перемещают внутри этой папки в _FLOW_Operations. Не удаляют и не освобождают место. Восстановление — из журнала без перезаписи.';$help.AutoSize=$false;$help.Dock='Fill';$layout.Controls.Add($help,0,0)
    $rootbar=New-Object Windows.Forms.TableLayoutPanel;$rootbar.Dock='Fill';$rootbar.ColumnCount=2;$rootbar.RowCount=1
    [void]$rootbar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)));[void]$rootbar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',150)))
    $rootPath=New-Object Windows.Forms.TextBox;$rootPath.Dock='Fill';$rootPath.ReadOnly=$true;$rootPath.BackColor=$panel;$rootPath.ForeColor=$fg
    $folder=New-Button 'Выбрать папку' 140;$rootbar.Controls.Add($rootPath,0,0);$rootbar.Controls.Add($folder,1,0);$layout.Controls.Add($rootbar,0,1)
    $bar=New-Object Windows.Forms.FlowLayoutPanel;$bar.Dock='Fill';$bar.WrapContents=$false
    $mode=New-Object Windows.Forms.ComboBox;$mode.DropDownStyle='DropDownList';$mode.Width=235;[void]$mode.Items.AddRange(@('Сортировать по категориям','Карантин выбранных','Карантин дубликатов'));$mode.SelectedIndex=0
    $filesButton=New-Button 'Выбрать файлы' 150;$keep=New-Button 'Оставить файл' 140;$selected=New-Label 'Нет файлов'
    $bar.Controls.AddRange(@($mode,$filesButton,$keep,$selected));$layout.Controls.Add($bar,0,2)
    $actionbar=New-Object Windows.Forms.FlowLayoutPanel;$actionbar.Dock='Fill';$actionbar.WrapContents=$false
    $preview=New-Button 'Предпросмотр + SHA-256' 210;$apply=New-Button 'Выполнить план' 155;$apply.BackColor=$accent;$apply.Enabled=$false
    $actionbar.Controls.AddRange(@($preview,$apply));$layout.Controls.Add($actionbar,0,3)
    $restorebar=New-Object Windows.Forms.FlowLayoutPanel;$restorebar.Dock='Fill';$restorebar.WrapContents=$false
    $operations=New-Object Windows.Forms.ComboBox;$operations.DropDownStyle='DropDownList';$operations.Width=335
    $inspect=New-Button 'Открыть журнал' 155;$restore=New-Button 'Восстановить' 150;$restore.Enabled=$false
    $restorebar.Controls.AddRange(@((New-Label 'Операции'),$operations,$inspect,$restore));$layout.Controls.Add($restorebar,0,4)
    $output=New-Object Windows.Forms.TextBox;$output.Dock='Fill';$output.ReadOnly=$true;$output.Multiline=$true;$output.ScrollBars='Both';$output.WordWrap=$false;$output.BackColor=$panel;$output.ForeColor=$fg;$output.Font=New-Object Drawing.Font('Consolas',10);$layout.Controls.Add($output,0,5)
    $status=New-Label 'Выбери папку. Никаких изменений до явного подтверждения.';$status.AutoSize=$false;$status.Dock='Fill';$layout.Controls.Add($status,0,6)
    $state=@{Files=@();Keep=$null;Plan=$null;RestorePlan=$null;Job=$null;Kind='';Closing=$false}
    function Invalidate-MovePreview {
        $state.Plan=$null;$state.RestorePlan=$null;$apply.Enabled=$false;$restore.Enabled=$false
        $selected.Text="$($state.Files.Count) файлов"+$(if($state.Keep){" · оставить: "+[IO.Path]::GetFileName($state.Keep)}else{''})
    }
    function Reload-MoveOperations {
        $operations.Items.Clear()
        if($rootPath.Text){try{foreach($id in [Flow.SafeMoves]::ListOperations($rootPath.Text)){[void]$operations.Items.Add($id)}}catch{$status.Text=$_.Exception.Message}}
    }
    function Render-MovePlan($plan) {
        $lines=@("Режим: $($plan.Mode)","Операция: $($plan.Id)","Папка: $($plan.Root)")
        if($plan.Keep){$lines+=@("ОСТАВИТЬ: $($plan.Keep)","SHA-256: $($plan.KeepHash)")}
        foreach($e in $plan.Entries){$lines+=@('',"$($e.Name) | $($e.Length) байт","SHA-256: $($e.Hash)","  -> "+$plan.Destination($e))}
        $lines -join $NL
    }
    function Set-MoveBusy([bool]$value){
        foreach($c in @($folder,$mode,$filesButton,$keep,$preview,$apply,$operations,$inspect,$restore)){$c.Enabled=-not $value}
        if(-not $value){$apply.Enabled=[bool]$state.Plan;$restore.Enabled=[bool]$state.RestorePlan;$keep.Enabled=$mode.SelectedIndex -eq 2}
    }
    $folder.Add_Click({
        $d=New-Object Windows.Forms.FolderBrowserDialog;$d.ShowNewFolderButton=$false
        try{if($d.ShowDialog($w) -eq 'OK'){$rootPath.Text=[Flow.SafeMoves]::ValidateRoot($d.SelectedPath);$state.Files=@();$state.Keep=$null;Invalidate-MovePreview;Reload-MoveOperations;$output.Clear()}}
        catch{$status.Text=$_.Exception.Message}finally{$d.Dispose()}
    })
    $filesButton.Add_Click({
        if(-not $rootPath.Text){$status.Text='Сначала выбери папку.';return}
        $d=New-Object Windows.Forms.OpenFileDialog;$d.InitialDirectory=$rootPath.Text;$d.Multiselect=$true;$d.CheckFileExists=$true;$d.Filter='Обычные файлы|*.txt;*.md;*.csv;*.pdf;*.doc;*.docx;*.xls;*.xlsx;*.ppt;*.pptx;*.odt;*.ods;*.rtf;*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.gif;*.tif;*.tiff;*.heic;*.wav;*.mp3;*.flac;*.ogg;*.m4a;*.aac;*.mp4;*.mkv;*.mov;*.avi;*.webm;*.zip;*.7z;*.rar;*.tar;*.gz'
        try{if($d.ShowDialog($w) -eq 'OK'){$state.Files=@($d.FileNames);Invalidate-MovePreview;$output.Text=$state.Files -join $NL}}finally{$d.Dispose()}
    })
    $keep.Add_Click({
        if(-not $rootPath.Text){return}
        $d=New-Object Windows.Forms.OpenFileDialog;$d.InitialDirectory=$rootPath.Text;$d.Multiselect=$false;$d.CheckFileExists=$true
        try{if($d.ShowDialog($w) -eq 'OK'){$state.Keep=$d.FileName;Invalidate-MovePreview}}finally{$d.Dispose()}
    })
    $mode.Add_SelectedIndexChanged({Invalidate-MovePreview;$keep.Enabled=$mode.SelectedIndex -eq 2})
    $operations.Add_SelectedIndexChanged({$state.RestorePlan=$null;$restore.Enabled=$false})
    $preview.Add_Click({
        try{
            Invalidate-MovePreview
            if(-not $rootPath.Text -or -not $state.Files.Count){throw 'Выбери папку и файлы.'}
            $kind=@('Sort','Quarantine','Duplicates')[$mode.SelectedIndex]
            if($kind -eq 'Duplicates' -and -not $state.Keep){throw 'Выбери сохраняемый файл.'}
            $state.Kind='Preview';$state.Job=[Flow.SafeMoves]::PrepareAsync($rootPath.Text,[string[]]$state.Files,$kind,$state.Keep);Set-MoveBusy $true;$status.Text='Вычисление SHA-256…'
        }catch{$status.Text=$_.Exception.Message}
    })
    $apply.Add_Click({
        if(-not $state.Plan){return}
        if([Windows.Forms.MessageBox]::Show($w,"Переместить ровно $($state.Plan.Entries.Count) файлов по показанному плану? Перезаписи и удаления нет. Журнал будет создан ДО переноса.",'FLOW. / перенос','YesNo','Warning',[Windows.Forms.MessageBoxDefaultButton]::Button2) -ne 'Yes'){return}
        try{
            $state.Kind='Apply';$state.Job=[Flow.SafeMoves]::ApplyAsync($state.Plan);$state.Plan=$null;$state.RestorePlan=$null;Set-MoveBusy $true;$status.Text='Запись журнала и перенос…'
        }catch{$status.Text=$_.Exception.Message}
    })
    $inspect.Add_Click({
        try{
            if(-not $operations.SelectedItem){throw 'Выбери операцию.'}
            $state.RestorePlan=[Flow.SafeMoves]::Load($rootPath.Text,[string]$operations.SelectedItem);$state.Plan=$null;$apply.Enabled=$false
            $output.Text="ВОССТАНОВЛЕНИЕ: файлы возвращаются в исходную папку, если исходное имя свободно.$NL"+(Render-MovePlan $state.RestorePlan);$restore.Enabled=$true
        }catch{$state.RestorePlan=$null;$restore.Enabled=$false;$status.Text=$_.Exception.Message}
    })
    $restore.Add_Click({
        if(-not $state.RestorePlan){return}
        if([Windows.Forms.MessageBox]::Show($w,'Восстановить файлы по показанному журналу? Занятые имена и изменённые файлы будут пропущены.','FLOW. / восстановление','YesNo','Question',[Windows.Forms.MessageBoxDefaultButton]::Button2) -ne 'Yes'){return}
        try{$state.Kind='Restore';$state.Job=[Flow.SafeMoves]::RestoreAsync($rootPath.Text,$state.RestorePlan.Id);$state.RestorePlan=$null;Set-MoveBusy $true;$status.Text='Проверка и восстановление…'}catch{$status.Text=$_.Exception.Message}
    })
    $poll=New-Object Windows.Forms.Timer;$poll.Interval=200
    $poll.Add_Tick({
        if(-not $state.Job -or -not $state.Job.IsCompleted){return}
        try{
            $result=$state.Job.GetAwaiter().GetResult()
            if($state.Kind -eq 'Preview'){$state.Plan=$result;$output.Text=Render-MovePlan $result;$status.Text='Предпросмотр готов. Файлы не изменены.'}
            else {
                $output.Text=(@("ЖУРНАЛ: $($result.Transaction)","Перемещено: $($result.Moved) · конфликты: $($result.Conflicts)")+$result.Messages) -join $NL
                $status.Text='Готово. Журнал сохранён. При остановке можно открыть и восстановить операцию.'
            }
        }catch{$status.Text=$_.Exception.Message;$output.Text=$_.Exception.ToString()}
        finally{$state.Job=$null;Reload-MoveOperations;Set-MoveBusy $false;if($state.Closing){$w.Close()}}
    })
    $w.Add_FormClosing({param($sender,$e)if($state.Job){$e.Cancel=$true;$state.Closing=$true;$status.Text='Закрытие после завершения текущей операции.'}})
    $keep.Enabled=$false;Set-FlowFormTheme $w
    try{$poll.Start();[void]$w.ShowDialog($Owner)}finally{$poll.Stop();$poll.Dispose();$w.Dispose()}
}
