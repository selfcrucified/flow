# FLOW. UiCommon.ps1
function New-Button([string]$label,[int]$width) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $label
    $b.Width = $width
    $b.Height = 34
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
    return $l
}

# Style native controls without overriding semantic chart/map colors.
function Set-FlowFormTheme($control) {
    if($control -is [Windows.Forms.ComboBox]){
        $control.FlatStyle='Flat';$control.BackColor=$panel;$control.ForeColor=$fg
    } elseif($control -is [Windows.Forms.NumericUpDown] -or $control -is [Windows.Forms.ListBox] -or $control -is [Windows.Forms.CheckedListBox]){
        $control.BackColor=$panel;$control.ForeColor=$fg
    } elseif($control -is [Windows.Forms.Button] -and $control.BackColor.ToArgb() -eq $accent.ToArgb()){
        $control.ForeColor=$onPrimary
        $control.FlatAppearance.MouseOverBackColor=$accentHover
    }
    foreach($child in $control.Controls){Set-FlowFormTheme $child}
}
