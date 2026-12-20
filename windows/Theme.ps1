# FLOW. BLACK ICE shared palette 1.1 (NOTES Dark/Light).
$script:FlowTheme=if($Light){'Light'}else{'Dark'}
function Convert-FlowColor([string]$hex) { [Drawing.ColorTranslator]::FromHtml($hex) }
$signature=Convert-FlowColor '#DC646E'
$accent=Convert-FlowColor '#9D404A'
$accentHover=Convert-FlowColor '#AC4953'
$onPrimary=Convert-FlowColor '#FFFFFF'
if($Light){
    $header=Convert-FlowColor '#FFFFFF';$bg=Convert-FlowColor '#F2F2F2';$onPrimary=$bg;$panel=Convert-FlowColor '#FFFFFF';$fg=Convert-FlowColor '#171717'
    $muted=Convert-FlowColor '#606060';$hover=Convert-FlowColor '#E4E4E4';$pressed=$hover
    $border=Convert-FlowColor '#D0D0D0';$raised=$hover;$disabled=$muted
    $success=Convert-FlowColor '#3E865F';$warning=Convert-FlowColor '#967024';$danger=$accent
    $mapPalette=@('#9D404A','#3D6FAD','#3E865F','#9F633F','#674497','#967024','#606060','#424242')
    $mapForeground=Convert-FlowColor '#FFFFFF'
} else {
    $header=Convert-FlowColor '#161616';$bg=Convert-FlowColor '#050505';$panel=Convert-FlowColor '#111111';$fg=Convert-FlowColor '#F5F5F5'
    $muted=Convert-FlowColor '#C4C4C4';$hover=Convert-FlowColor '#252525';$pressed=Convert-FlowColor '#393939'
    $border=Convert-FlowColor '#343434';$raised=Convert-FlowColor '#202020';$disabled=Convert-FlowColor '#777777'
    $success=Convert-FlowColor '#80D5A2';$warning=Convert-FlowColor '#D6B66C';$danger=Convert-FlowColor '#FF929B'
    $mapPalette=@('#DC646E','#9BBCF5','#80D5A2','#E0A075','#B79CE5','#D6B66C','#C4C4C4','#393939')
    $mapForeground=Convert-FlowColor '#111111'
}
