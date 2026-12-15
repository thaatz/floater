Add-Type -AssemblyName System.Windows.Forms
$form = New-Object System.Windows.Forms.Form
$form.Text = "FloaterToggleTest"
$form.Size = New-Object System.Drawing.Size(500, 200)
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
$form.Location = New-Object System.Drawing.Point(300, 300)
[void]$form.ShowDialog()
