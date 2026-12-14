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
    $b.BackColor = $panel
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
