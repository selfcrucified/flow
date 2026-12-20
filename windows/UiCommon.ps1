# FLOW. Shared BLACK ICE widgets / typography / palette.
if(-not ('Flow.ThemeControls' -as [type])){
    Add-Type -Path (Join-Path $PSScriptRoot 'ThemeControls.cs') -ReferencedAssemblies @('System.dll','System.Drawing.dll','System.Windows.Forms.dll') -ErrorAction Stop
}
[Flow.ThemeFonts]::Initialize($PSScriptRoot)
[Flow.ThemeControls]::Configure((-not $Light),$bg,$panel,$header,$raised,$hover,$pressed,$border,$fg,$muted,$disabled,$signature,$accent,$accentHover,$onPrimary)
function Get-FlowFont([int]$size=10,[switch]$Heading) {
    return [Flow.ThemeFonts]::Get([bool]$Heading,[single]$size)
}
function New-FlowForm {
    $f=New-Object Windows.Forms.Form
    # Build every window in logical 96-DPI units, then scale exactly once.
    $f.AutoScaleMode='None'
    return $f
}
function New-Button([string]$label,[int]$width) {
    $b = New-Object Flow.FlowButton
    $b.Text = $label
    $b.Width = $width
    $b.Height = 36
    $b.Font = Get-FlowFont
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.FlatAppearance.MouseOverBackColor = $hover
    $b.FlatAppearance.MouseDownBackColor = $pressed
    $b.UseVisualStyleBackColor = $false
    $b.BackColor = $raised
    $b.ForeColor = $fg
    $b.Margin = New-Object Windows.Forms.Padding(3)
    return $b
}
function New-Label([string]$value) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $value
    $l.AutoSize = $true
    $l.ForeColor = $muted
    $l.Font = Get-FlowFont
    return $l
}

# Preserve native accessibility, semantic colors and monospace technical fields.
function Set-FlowFormTheme($control) {
    if($control -is [Windows.Forms.Form]){
        if($control.AutoScaleMode -eq 'None'){
            $control.SuspendLayout()
            try {
                $control.AutoScaleMode='Dpi'
                $control.AutoScaleDimensions=[Drawing.SizeF]::new(96,96)
                $control.PerformAutoScale()
            } finally {$control.ResumeLayout($true)}
        }
        if($script:FlowIcon){$control.Icon=$script:FlowIcon}
        [Flow.ThemeControls]::StyleWindow($control)
    }
    if($control -is [Flow.FlowComboBox]){
        $control.ApplyTheme()
    } elseif($control -is [Flow.FlowTabs]){
        $control.ApplyTheme()
    } elseif($control -is [Windows.Forms.TextBoxBase]){
        [Flow.ThemeControls]::StyleTextBox($control)
        if(-not $control.ReadOnly){$control.BackColor=$panel}
    } elseif($control -is [Windows.Forms.ListBox]){
        $control.BackColor=$panel;$control.ForeColor=$fg
        [Flow.ThemeControls]::StyleList($control)
    } elseif($control -is [Windows.Forms.NumericUpDown]){
        $control.BackColor=$panel;$control.ForeColor=$fg
    } elseif($control -is [Windows.Forms.ListView]){
        [Flow.ThemeControls]::StyleDetails($control)
    } elseif($control -is [Windows.Forms.CheckBox]){
        $control.FlatStyle='Flat';$control.ForeColor=$fg
        $control.FlatAppearance.BorderColor=$border
        $control.FlatAppearance.CheckedBackColor=$accent
        $control.FlatAppearance.MouseOverBackColor=$hover
    } elseif($control -is [Windows.Forms.Button] -and $control.BackColor.ToArgb() -eq $accent.ToArgb()){
        $control.ForeColor=$onPrimary
        $control.FlatAppearance.MouseOverBackColor=$accentHover
    }
    foreach($child in $control.Controls){Set-FlowFormTheme $child}
}
