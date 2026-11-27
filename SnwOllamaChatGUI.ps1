Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Data

# ==================== App Paths ====================
$script:AppVersion         = "0.142"
$script:AppDataDir         = Join-Path $env:APPDATA "SnwOllamaChat"
$script:SettingsFile       = Join-Path $script:AppDataDir "settings.json"
$script:ConvosDir          = Join-Path $script:AppDataDir "conversations"
if (-not (Test-Path $script:AppDataDir)) { New-Item -ItemType Directory -Path $script:AppDataDir -Force | Out-Null }
if (-not (Test-Path $script:ConvosDir))  { New-Item -ItemType Directory -Path $script:ConvosDir  -Force | Out-Null }

# ==================== Design System (High-Contrast Dual Theme) ====================
$script:Palette = @{
    Light = @{
        Bg="#FFFFFF"; BgSecondary="#F7F8FA"; BgTertiary="#EEF0F4"; HeaderBg="#FFFFFF"
        Border="#E5E7EB"; BorderStrong="#D1D5DB"
        Text="#111827"; TextMuted="#4B5563"; TextSubtle="#6B7280"
        HoverBg="#F3F4F6"; HoverText="#111827"
        Accent="#2563EB"; AccentHover="#1D4ED8"; AccentSoft="#EFF6FF"; AccentText="#1D4ED8"
        Success="#10B981"; Danger="#DC2626"; DangerHover="#B91C1C"
        UserBubble="#EFF6FF"; UserBorder="#BFDBFE"; AiBubble="#FFFFFF"; AiBorder="#E5E7EB"
        CodeBg="#F6F8FA"; CodeBorder="#D0D7DE"; CodeHeaderBg="#EAEEF2"; CodeText="#1F2328"
        InlineCodeBg="#EEF2F6"; BtnBg="#E5E7EB"; BtnText="#1F2937"
    }
    Dark = @{
        Bg="#0F1115"; BgSecondary="#181B21"; BgTertiary="#22262E"; HeaderBg="#14171D"
        Border="#2D323C"; BorderStrong="#3E444F"
        Text="#E5E7EB"; TextMuted="#9CA3AF"; TextSubtle="#94A3B8"
        HoverBg="#22262E"; HoverText="#F9FAFB"
        Accent="#3B82F6"; AccentHover="#60A5FA"; AccentSoft="#1E3A5F"; AccentText="#93C5FD"
        Success="#34D399"; Danger="#F87171"; DangerHover="#EF4444"
        UserBubble="#172A45"; UserBorder="#2E5A8F"; AiBubble="#181B21"; AiBorder="#2D323C"
        CodeBg="#14181F"; CodeBorder="#2D323C"; CodeHeaderBg="#1F242C"; CodeText="#E5E7EB"
        InlineCodeBg="#282E38"; BtnBg="#252A34"; BtnText="#E5E7EB"
    }
}

# ==================== Configuration ====================
$script:OllamaHost             = "127.0.0.1"
$script:OllamaPort             = 11434
$script:OllamaChatUrl          = "http://$($script:OllamaHost):$($script:OllamaPort)/api/chat"
$script:OllamaTagsUrl          = "http://$($script:OllamaHost):$($script:OllamaPort)/api/tags"
$script:ModelName              = "llama3.2:1b"
$script:SystemPrompt           = "You are a helpful multilingual assistant. Always reply in the SAME language the user writes in. If the user writes in Arabic, answer in Arabic. Give clear, complete, and useful answers. Use Markdown tables and quotes when appropriate."
$script:SpeedPreset            = "Quality"
$script:KeepAlive              = "5m"
$script:NumCtx                 = "4096"
$script:NumThread              = "0"
$script:Temperature            = "0.7"
$script:TopP                   = "0.9"
$script:TopK                   = "40"
$script:RepeatPenalty          = "1.1"
$script:Seed                   = "-1"
$script:TableRenderMode        = "FlowTable"
$script:UiFontFamily           = "Segoe UI, Tahoma"
$script:CodeFontFamily         = "Consolas"
$script:ChatFontSize           = 15
$script:CodeFontSize           = 13
$script:MaxFileSizeMB          = 5

# ==================== Runtime State ====================
$script:OllamaProcess          = $null
$script:ChatHistory            = New-Object System.Collections.ArrayList
$script:VisibleMessages        = New-Object System.Collections.ArrayList
$script:SessionLog             = New-Object System.Collections.ArrayList
$script:AttachedFiles          = New-Object System.Collections.ArrayList
$script:AllBubbles             = New-Object System.Collections.ArrayList
$script:AvailableModels        = New-Object System.Collections.ArrayList
$script:IsBusy                 = $false
$script:IsRtl                  = $false
$script:IsDarkMode             = $true
$script:ClearKeepsContext      = $true
$script:ShowCodePreview        = $true
$script:SendWithCtrlEnter      = $false
$script:DiagWindow             = $null
$script:SettingsWindow         = $null
$script:StreamQueue            = $null
$script:StreamTimer            = $null
$script:SendPs                 = $null
$script:SendAsync              = $null
$script:ActiveAssistantBody    = $null
$script:ActiveAssistantRich    = $null
$script:ActiveAssistantEntry   = $null
$script:CurrentAssistantText   = ""
$script:UserIsScrollingUp      = $false
$script:PreviewViewMode        = "Code"

# ==================== Logging ====================
function Write-SessionLog {
    param([string]$Message, [string]$Level = "INFO")
    $time = Get-Date -Format "HH:mm:ss"
    $entry = "[$time] [$Level] $Message"
    [void]$script:SessionLog.Add($entry)
    $color = switch ($Level) { "ERROR" { "Red" } "WARN" { "Yellow" } default { "Cyan" } }
    Write-Host $entry -ForegroundColor $color
}

function Invoke-SafeShowDialog {
    param($WindowObject)
    if ($null -ne $WindowObject) {
        try { return $WindowObject.ShowDialog() }
        catch { Write-SessionLog "ShowDialog error: $($_.Exception.Message)" "ERROR" }
    }
    return $null
}

function Read-FileSafely {
    param([string]$FilePath)
    if (-not (Test-Path $FilePath)) { return "" }
    try { return [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8) } catch {}
    try { return [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::Default) } catch {}
    try { return [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::Unicode) } catch { return "" }
}

# ==================== Settings Persistence ====================
function Save-AppSettings {
    try {
        $cfg = [ordered]@{
            Version           = $script:AppVersion
            OllamaHost        = $script:OllamaHost
            OllamaPort        = $script:OllamaPort
            ModelName         = $script:ModelName
            SystemPrompt      = $script:SystemPrompt
            SpeedPreset       = $script:SpeedPreset
            KeepAlive         = $script:KeepAlive
            NumCtx            = $script:NumCtx
            NumThread         = $script:NumThread
            Temperature       = $script:Temperature
            TopP              = $script:TopP
            TopK              = $script:TopK
            RepeatPenalty     = $script:RepeatPenalty
            Seed              = $script:Seed
            IsDarkMode        = $script:IsDarkMode
            IsRtl             = $script:IsRtl
            ShowCodePreview   = $script:ShowCodePreview
            ClearKeepsContext = $script:ClearKeepsContext
            SendWithCtrlEnter = $script:SendWithCtrlEnter
            TableRenderMode   = $script:TableRenderMode
            UiFontFamily      = $script:UiFontFamily
            CodeFontFamily    = $script:CodeFontFamily
            ChatFontSize      = $script:ChatFontSize
            CodeFontSize      = $script:CodeFontSize
        }
        $json = ($cfg | ConvertTo-Json -Depth 6)
        $tempPath = "$($script:SettingsFile).tmp"
        [System.IO.File]::WriteAllText($tempPath, $json, [System.Text.Encoding]::UTF8)
        if (Test-Path $tempPath) { Move-Item -Path $tempPath -Destination $script:SettingsFile -Force }
    } catch {
        Write-SessionLog "Failed to save settings: $($_.Exception.Message)" "ERROR"
    }
}

function Load-AppSettings {
    if (-not (Test-Path $script:SettingsFile)) { return $true }
    try {
        $raw = Read-FileSafely -FilePath $script:SettingsFile
        if ([string]::IsNullOrWhiteSpace($raw)) { return $true }
        $cfg = $raw | ConvertFrom-Json

        if ($cfg.OllamaHost) { $script:OllamaHost = $cfg.OllamaHost }
        if ($cfg.OllamaPort) { $script:OllamaPort = $cfg.OllamaPort }
        if ($cfg.ModelName) { $script:ModelName = $cfg.ModelName }
        if ($cfg.SystemPrompt) { $script:SystemPrompt = $cfg.SystemPrompt }
        if ($cfg.SpeedPreset) { $script:SpeedPreset = $cfg.SpeedPreset }
        if ($cfg.KeepAlive) { $script:KeepAlive = $cfg.KeepAlive }
        if ($cfg.NumCtx) { $script:NumCtx = $cfg.NumCtx }
        if ($cfg.NumThread) { $script:NumThread = $cfg.NumThread }
        if ($cfg.Temperature) { $script:Temperature = $cfg.Temperature }
        if ($cfg.TopP) { $script:TopP = $cfg.TopP }
        if ($cfg.TopK) { $script:TopK = $cfg.TopK }
        if ($cfg.RepeatPenalty) { $script:RepeatPenalty = $cfg.RepeatPenalty }
        if ($cfg.Seed) { $script:Seed = $cfg.Seed }
        if ($cfg.TableRenderMode) { $script:TableRenderMode = $cfg.TableRenderMode }
        if ($cfg.UiFontFamily) { $script:UiFontFamily = $cfg.UiFontFamily }
        if ($cfg.CodeFontFamily) { $script:CodeFontFamily = $cfg.CodeFontFamily }
        if ($cfg.ChatFontSize -and [int]$cfg.ChatFontSize -ge 11) { $script:ChatFontSize = [int]$cfg.ChatFontSize }
        if ($cfg.CodeFontSize -and [int]$cfg.CodeFontSize -ge 10) { $script:CodeFontSize = [int]$cfg.CodeFontSize }
        if ($null -ne $cfg.IsDarkMode) { $script:IsDarkMode = [bool]$cfg.IsDarkMode }
        if ($null -ne $cfg.IsRtl) { $script:IsRtl = [bool]$cfg.IsRtl }
        if ($null -ne $cfg.ShowCodePreview) { $script:ShowCodePreview = [bool]$cfg.ShowCodePreview }
        if ($null -ne $cfg.ClearKeepsContext) { $script:ClearKeepsContext = [bool]$cfg.ClearKeepsContext }
        if ($null -ne $cfg.SendWithCtrlEnter) { $script:SendWithCtrlEnter = [bool]$cfg.SendWithCtrlEnter }
        $script:OllamaChatUrl = "http://$($script:OllamaHost):$($script:OllamaPort)/api/chat"
        $script:OllamaTagsUrl = "http://$($script:OllamaHost):$($script:OllamaPort)/api/tags"
        return $true
    } catch {
        return $true
    }
}

function Reset-AllSettings {
    $ans = [System.Windows.MessageBox]::Show(
        "This will reset ALL settings to defaults and close the app.`nA backup of the current settings will be saved.`n`nContinue?",
        "Reset Settings", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Question)
    if ($ans -ne [System.Windows.MessageBoxResult]::Yes) { return }
    try {
        if (Test-Path $script:SettingsFile) {
            $bak = "$($script:SettingsFile).backup_$(Get-Date -Format 'yyyyMMddHHmmss')"
            Move-Item -Path $script:SettingsFile -Destination $bak -Force -ErrorAction SilentlyContinue
            Write-SessionLog "Settings backed up to: $bak" "INFO"
        }
    } catch {}
    [System.Windows.MessageBox]::Show(
        "Settings have been reset. Please restart the application for all changes to take effect.",
        "Settings Reset", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information) | Out-Null
    try { if ($script:SettingsWindow) { $script:SettingsWindow.Close() } } catch {}
    try { $script:Window.Close() } catch {}
}

Load-AppSettings | Out-Null

# ==================== Main Window XAML ====================
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        x:Name="MainWindow" Title="SnwOllamaChat" Height="600" Width="800"
        FlowDirection="LeftToRight" WindowStartupLocation="CenterScreen"
        Background="#F7F8FA" FontFamily="Segoe UI">
    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="56"/><RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <Border x:Name="HeaderBar" Grid.Row="0" Background="#FFFFFF"
                BorderBrush="#E5E7EB" BorderThickness="0,0,0,1" Padding="16,0">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="BrandTitleText" Grid.Column="0" Text="SnwOllama" FontSize="16" FontWeight="SemiBold"
                           Foreground="#111827" VerticalAlignment="Center" Margin="0,0,20,0"/>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button x:Name="MenuFileBtn" Content="File" Height="32" Padding="12,0" Margin="0,0,4,0"
                            Background="Transparent" BorderThickness="0" Foreground="#4B5563" FontSize="13" FontWeight="Medium" Cursor="Hand"/>
                    <Button x:Name="MenuOllamaBtn" Content="Ollama" Height="32" Padding="12,0" Margin="0,0,4,0"
                            Background="Transparent" BorderThickness="0" Foreground="#4B5563" FontSize="13" FontWeight="Medium" Cursor="Hand"/>
                    <Button x:Name="MenuSettingsBtn" Content="Settings" Height="32" Padding="12,0" Margin="0,0,4,0"
                            Background="Transparent" BorderThickness="0" Foreground="#4B5563" FontSize="13" FontWeight="Medium" Cursor="Hand"/>
                    <Button x:Name="MenuClearBtn" Content="Clear" Height="32" Padding="12,0"
                            Background="Transparent" BorderThickness="0" Foreground="#4B5563" FontSize="13" FontWeight="Medium" Cursor="Hand"/>
                </StackPanel>
                <TextBlock Grid.Column="2" x:Name="HeaderModelLabel" Text="llama3.2:1b"
                           FontSize="12" FontWeight="Medium" Foreground="#4B5563" VerticalAlignment="Center"
                           HorizontalAlignment="Center"/>
                <Button x:Name="HeaderThemeBtn" Grid.Column="3" Content="Dark" Height="32" Padding="10,0"
                        Background="Transparent" BorderThickness="1" BorderBrush="#E5E7EB" FontSize="12" FontWeight="SemiBold"
                        Foreground="#4B5563" VerticalAlignment="Center" Margin="0,0,6,0" Cursor="Hand" ToolTip="Toggle Light / Dark theme"/>
                <Button x:Name="HeaderDirBtn" Grid.Column="4" Content="LTR" Width="46" Height="32"
                        Background="Transparent" BorderThickness="1" BorderBrush="#E5E7EB" FontSize="11" FontWeight="SemiBold"
                        Foreground="#4B5563" VerticalAlignment="Center" Cursor="Hand" ToolTip="Toggle RTL / LTR direction"/>
            </Grid>
        </Border>

        <Popup x:Name="FilePopup" PlacementTarget="{Binding ElementName=MenuFileBtn}" Placement="Bottom" StaysOpen="False" AllowsTransparency="True">
            <Border Background="White" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="8" Padding="4" Margin="0,4,0,0">
                <Border.Effect><DropShadowEffect BlurRadius="16" Opacity="0.14" ShadowDepth="2"/></Border.Effect>
                <StackPanel Width="220">
                    <Button x:Name="NewChatButton" Content="New Chat (Reset Context)" Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Button x:Name="OpenChatButton" Content="Open Conversation..." Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Button x:Name="SaveChatButton" Content="Save Conversation..." Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Separator Margin="4"/>
                    <Button x:Name="ExportButton" Content="Export Chat (txt)..." Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Button x:Name="SaveLogButton" Content="Save Session Log..." Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Separator Margin="4"/>
                    <Button x:Name="ExitButton" Content="Exit" Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                </StackPanel>
            </Border>
        </Popup>

        <Popup x:Name="OllamaPopup" PlacementTarget="{Binding ElementName=MenuOllamaBtn}" Placement="Bottom" StaysOpen="False" AllowsTransparency="True">
            <Border Background="White" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="8" Padding="4" Margin="0,4,0,0">
                <Border.Effect><DropShadowEffect BlurRadius="16" Opacity="0.14" ShadowDepth="2"/></Border.Effect>
                <StackPanel Width="220">
                    <Button x:Name="StartOllamaButton" Content="Start Ollama Server" Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Button x:Name="RefreshButton" Content="Diagnostics..." Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Button x:Name="ModelsMenuButton" Content="Manage Models..." Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                </StackPanel>
            </Border>
        </Popup>

        <Popup x:Name="SettingsPopup" PlacementTarget="{Binding ElementName=MenuSettingsBtn}" Placement="Bottom" StaysOpen="False" AllowsTransparency="True">
            <Border Background="White" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="8" Padding="4" Margin="0,4,0,0">
                <Border.Effect><DropShadowEffect BlurRadius="16" Opacity="0.14" ShadowDepth="2"/></Border.Effect>
                <StackPanel Width="260">
                    <Button x:Name="SettingsButton" Content="Configuration &amp; Fonts..." Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Button x:Name="ThemeButton" Content="Toggle Theme" Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Button x:Name="DirectionButton" Content="Toggle Text Direction" Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                    <Button x:Name="CodePreviewMenuButton" Content="Toggle Preview Pane" Height="32" HorizontalContentAlignment="Left" Padding="10,0" Background="Transparent" BorderThickness="0" Cursor="Hand"/>
                </StackPanel>
            </Border>
        </Popup>

        <Grid x:Name="MainContentGrid" Grid.Row="1">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/><ColumnDefinition Width="4"/><ColumnDefinition Width="460"/>
            </Grid.ColumnDefinitions>
            <Border x:Name="ChatContainerBorder" Grid.Column="0" Background="White" Padding="0" AllowDrop="True">
                <ScrollViewer x:Name="ChatScroll" VerticalScrollBarVisibility="Auto" Padding="20,16,20,16">
                    <StackPanel x:Name="ChatPanel"/>
                </ScrollViewer>
            </Border>
            <GridSplitter x:Name="MainSplitter" Grid.Column="1" Width="4" HorizontalAlignment="Stretch" Background="#E5E7EB" ShowsPreview="True"/>
            <Border x:Name="CodePreviewBorder" Grid.Column="2" Background="#F7F8FA" Padding="12">
                <Grid>
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                    <Grid Grid.Row="0" Margin="0,0,0,10">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <TextBlock x:Name="PreviewHeaderTitle" Grid.Column="0" Text="Preview" FontWeight="SemiBold" FontSize="13" Foreground="#4B5563" VerticalAlignment="Center"/>
                        <StackPanel Grid.Column="1" Orientation="Horizontal">
                            <Button x:Name="ViewSourceBtn" Content="Code" Height="26" Padding="12,0" Margin="0,0,4,0" FontSize="12" Background="#2563EB" Foreground="White" BorderThickness="0" Cursor="Hand"/>
                            <Button x:Name="ViewWebBtn" Content="Web" Height="26" Padding="12,0" FontSize="12" Background="#E5E7EB" Foreground="#1F2937" BorderThickness="0" Cursor="Hand"/>
                        </StackPanel>
                    </Grid>
                    <Border x:Name="PreviewCardBorder" Grid.Row="1" Background="White" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="8">
                        <TabControl x:Name="CodePreviewTabs" Background="Transparent" BorderThickness="0"/>
                    </Border>
                    <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
                        <Button x:Name="OpenPreviewButton" Content="Open" Height="28" Padding="14,0" Margin="0,0,6,0" Background="#E5E7EB" Foreground="#1F2937" BorderThickness="0" FontSize="12" Cursor="Hand"/>
                        <Button x:Name="SavePreviewButton" Content="Save" Height="28" Padding="14,0" Margin="0,0,6,0" Background="#E5E7EB" Foreground="#1F2937" BorderThickness="0" FontSize="12" Cursor="Hand"/>
                        <Button x:Name="SaveAllButton" Content="Save All" Height="28" Padding="14,0" Background="#E5E7EB" Foreground="#1F2937" BorderThickness="0" FontSize="12" Cursor="Hand"/>
                    </StackPanel>
                </Grid>
            </Border>
        </Grid>

        <Border x:Name="InputBarBorder" Grid.Row="2" Background="White" BorderBrush="#E5E7EB" BorderThickness="0,1,0,0" Padding="20,12">
            <StackPanel>
                <Border x:Name="FileIndicatorBorder" Background="#EFF6FF" CornerRadius="8" Padding="10,6" Margin="0,0,0,8" Visibility="Collapsed" BorderBrush="#BFDBFE" BorderThickness="1">
                    <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <TextBlock x:Name="FileIndicatorText" Grid.Column="0" Text="" VerticalAlignment="Center" FontSize="12" Foreground="#1D4ED8" TextTrimming="CharacterEllipsis"/>
                        <Button x:Name="RemoveFileButton" Grid.Column="1" Content="X" Width="24" Height="24" Background="Transparent" BorderThickness="0" Foreground="#DC2626" FontWeight="Bold" Cursor="Hand" ToolTip="Remove all attachments"/>
                    </Grid>
                </Border>
                <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <Border x:Name="InputWrapperBorder" Grid.Column="0" Background="#F7F8FA" BorderBrush="#E5E7EB" BorderThickness="1" CornerRadius="12">
                        <TextBox x:Name="InputBox" Height="72" Padding="12,10" TextWrapping="Wrap" AcceptsReturn="True" AllowDrop="True" VerticalScrollBarVisibility="Auto" FontSize="14" Background="Transparent" BorderThickness="0" VerticalContentAlignment="Top"/>
                    </Border>
                    <Button x:Name="AttachButton" Grid.Column="1" Content="+" Width="44" Height="44" Margin="10,0,0,0" FontSize="20" Background="#F7F8FA" Foreground="#4B5563" BorderThickness="1" BorderBrush="#E5E7EB" Cursor="Hand" VerticalAlignment="Bottom" ToolTip="Attach files"/>
                    <Button x:Name="SendButton" Grid.Column="2" Content="Send" Width="74" Height="44" Margin="8,0,0,0" FontSize="13" FontWeight="SemiBold" Background="#2563EB" Foreground="White" BorderThickness="0" Cursor="Hand" VerticalAlignment="Bottom" ToolTip="Send message"/>
                </Grid>
                <Grid Margin="0,6,0,0">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                    <TextBlock Grid.Column="0" x:Name="InputHintText" Text="Enter to send - Shift+Enter for new line (Drag &amp; drop files supported)" FontSize="11" Foreground="#6B7280" VerticalAlignment="Center"/>
                    <Button x:Name="StopButton" Grid.Column="1" Content="Stop" Height="26" Padding="14,0" FontSize="12" FontWeight="SemiBold" Background="#DC2626" Foreground="White" BorderThickness="0" Cursor="Hand" IsEnabled="False" Visibility="Collapsed"/>
                </Grid>
            </StackPanel>
        </Border>

        <Border x:Name="StatusBarBorder" Grid.Row="3" Background="#F7F8FA" Padding="20,6" BorderBrush="#E5E7EB" BorderThickness="0,1,0,0">
            <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <Ellipse x:Name="StatusDot" Grid.Column="0" Width="8" Height="8" Fill="Gray" VerticalAlignment="Center" Margin="0,0,8,0"/>
                <TextBlock x:Name="StatusLabel" Grid.Column="1" Text="Checking..." VerticalAlignment="Center" FontSize="11" Foreground="#4B5563"/>
                <TextBlock x:Name="StatsLabel" Grid.Column="2" Text="" VerticalAlignment="Center" FontSize="11" Foreground="#6B7280"/>
            </Grid>
        </Border>
    </Grid>
</Window>
"@

try {
    $reader = New-Object System.Xml.XmlNodeReader $xaml
    $script:Window = [Windows.Markup.XamlReader]::Load($reader)
} catch {
    [System.Windows.MessageBox]::Show("XAML Error: $($_.Exception.Message)", "Fatal Error")
    exit
}

# ==================== FindName ====================
$script:MainContentGrid     = $script:Window.FindName("MainContentGrid")
$script:ChatContainerBorder = $script:Window.FindName("ChatContainerBorder")
$script:CodePreviewBorder   = $script:Window.FindName("CodePreviewBorder")
$script:PreviewCardBorder   = $script:Window.FindName("PreviewCardBorder")
$script:PreviewHeaderTitle  = $script:Window.FindName("PreviewHeaderTitle")
$script:MainSplitter        = $script:Window.FindName("MainSplitter")
$script:CodePreviewTabs     = $script:Window.FindName("CodePreviewTabs")
$script:ViewSourceBtn       = $script:Window.FindName("ViewSourceBtn")
$script:ViewWebBtn          = $script:Window.FindName("ViewWebBtn")
$script:ChatPanel           = $script:Window.FindName("ChatPanel")
$script:ChatScroll          = $script:Window.FindName("ChatScroll")
$script:InputBarBorder      = $script:Window.FindName("InputBarBorder")
$script:InputWrapperBorder  = $script:Window.FindName("InputWrapperBorder")
$script:InputBox            = $script:Window.FindName("InputBox")
$script:SendButton          = $script:Window.FindName("SendButton")
$script:StopButton          = $script:Window.FindName("StopButton")
$script:AttachButton        = $script:Window.FindName("AttachButton")
$script:FileIndicatorBorder = $script:Window.FindName("FileIndicatorBorder")
$script:FileIndicatorText   = $script:Window.FindName("FileIndicatorText")
$script:RemoveFileButton    = $script:Window.FindName("RemoveFileButton")
$script:StatusLabel         = $script:Window.FindName("StatusLabel")
$script:StatusDot           = $script:Window.FindName("StatusDot")
$script:StatsLabel          = $script:Window.FindName("StatsLabel")
$script:StartOllamaBtn      = $script:Window.FindName("StartOllamaButton")
$script:RefreshButton       = $script:Window.FindName("RefreshButton")
$script:ModelsMenuButton    = $script:Window.FindName("ModelsMenuButton")
$script:SettingsButton      = $script:Window.FindName("SettingsButton")
$script:ThemeButton         = $script:Window.FindName("ThemeButton")
$script:DirectionBtn        = $script:Window.FindName("DirectionButton")
$script:CodePreviewMenuBtn  = $script:Window.FindName("CodePreviewMenuButton")
$script:ExportButton        = $script:Window.FindName("ExportButton")
$script:SaveLogButton       = $script:Window.FindName("SaveLogButton")
$script:NewChatButton       = $script:Window.FindName("NewChatButton")
$script:OpenChatButton      = $script:Window.FindName("OpenChatButton")
$script:SaveChatButton      = $script:Window.FindName("SaveChatButton")
$script:ExitButton          = $script:Window.FindName("ExitButton")
$script:OpenPreviewButton   = $script:Window.FindName("OpenPreviewButton")
$script:SavePreviewButton   = $script:Window.FindName("SavePreviewButton")
$script:SaveAllButton       = $script:Window.FindName("SaveAllButton")
$script:HeaderBar           = $script:Window.FindName("HeaderBar")
$script:BrandTitleText      = $script:Window.FindName("BrandTitleText")
$script:HeaderModelLabel    = $script:Window.FindName("HeaderModelLabel")
$script:HeaderThemeBtn      = $script:Window.FindName("HeaderThemeBtn")
$script:HeaderDirBtn        = $script:Window.FindName("HeaderDirBtn")
$script:MenuFileBtn         = $script:Window.FindName("MenuFileBtn")
$script:MenuOllamaBtn       = $script:Window.FindName("MenuOllamaBtn")
$script:MenuSettingsBtn     = $script:Window.FindName("MenuSettingsBtn")
$script:MenuClearBtn        = $script:Window.FindName("MenuClearBtn")
$script:FilePopup           = $script:Window.FindName("FilePopup")
$script:OllamaPopup         = $script:Window.FindName("OllamaPopup")
$script:SettingsPopup       = $script:Window.FindName("SettingsPopup")
$script:InputHintText       = $script:Window.FindName("InputHintText")
$script:StatusBarBorder     = $script:Window.FindName("StatusBarBorder")

# ==================== Helpers ====================
function Brush([string]$hex) { return [System.Windows.Media.BrushConverter]::new().ConvertFromString($hex) }

function Get-Color {
    param([string]$Key)
    $mode = if ($script:IsDarkMode) { "Dark" } else { "Light" }
    return $script:Palette[$mode][$Key]
}

function Get-Brush2 {
    param([string]$Key)
    return Brush (Get-Color $Key)
}

function Test-OllamaPort {
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        try {
            $task = $client.ConnectAsync($script:OllamaHost, [int]$script:OllamaPort)
            if (-not $task.Wait(200)) { return $false }
            return ($task.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion)
        } finally { $client.Dispose() }
    } catch { return $false }
}

function Set-StatusUi {
    param([string]$State, [string]$Text)
    $color = switch ($State) {
        "running"  { Get-Brush2 "Success" }
        "stopped"  { Get-Brush2 "Danger" }
        "starting" { [System.Windows.Media.Brushes]::Orange }
        default    { Get-Brush2 "TextSubtle" }
    }
    if ($null -ne $script:StatusDot) { $script:StatusDot.Fill = $color }
    if ($null -ne $script:StatusLabel) { $script:StatusLabel.Text = $Text }
    if ($null -ne $script:HeaderModelLabel) { $script:HeaderModelLabel.Text = $script:ModelName }
}

function Update-OllamaStatus {
    if (Test-OllamaPort) {
        Set-StatusUi "running" "Ollama is running at $($script:OllamaHost):$($script:OllamaPort)"
        if ($script:StartOllamaBtn) { $script:StartOllamaBtn.IsEnabled = $false }
        return $true
    } else {
        Set-StatusUi "stopped" "Ollama is stopped"
        if ($script:StartOllamaBtn) { $script:StartOllamaBtn.IsEnabled = $true }
        return $false
    }
}

function Show-OpenFileDialog {
    param([string]$Message, [string]$FilePath)
    $result = [System.Windows.MessageBox]::Show("$Message`n`nOpen now?", "Success",
        [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Information)
    if ($result -eq [System.Windows.MessageBoxResult]::Yes) { Start-Process $FilePath }
}

# ==================== Markdown ====================
function Add-MarkdownInlines {
    param($paragraph, [string]$text, [bool]$isDark)
    if ([string]::IsNullOrEmpty($text)) { return }
    $i = 0; $len = $text.Length
    $codeBg = Get-Color "InlineCodeBg"
    while ($i -lt $len) {
        $c = $text[$i]
        if ($c -eq "`n") { [void]$paragraph.Inlines.Add((New-Object System.Windows.Documents.LineBreak)); $i++; continue }
        if ($c -eq "`r") { $i++; continue }
        if ($i + 1 -lt $len -and $text[$i] -eq '*' -and $text[$i+1] -eq '*') {
            $end = $text.IndexOf('**', $i + 2)
            if ($end -gt 0) {
                $run = New-Object System.Windows.Documents.Run($text.Substring($i + 2, $end - $i - 2))
                $run.FontWeight = "Bold"
                [void]$paragraph.Inlines.Add($run); $i = $end + 2; continue
            }
        }
        if ($c -eq '`') {
            $end = $text.IndexOf('`', $i + 1)
            if ($end -gt 0) {
                $run = New-Object System.Windows.Documents.Run($text.Substring($i + 1, $end - $i - 1))
                $run.FontFamily = $script:CodeFontFamily; $run.Background = Brush $codeBg
                [void]$paragraph.Inlines.Add($run); $i = $end + 1; continue
            }
        }
        if ($c -eq '*') {
            $end = $text.IndexOf('*', $i + 1)
            if ($end -gt 0) {
                $run = New-Object System.Windows.Documents.Run($text.Substring($i + 1, $end - $i - 1))
                $run.FontStyle = "Italic"
                [void]$paragraph.Inlines.Add($run); $i = $end + 1; continue
            }
        }
        $next = $i + 1
        while ($next -lt $len -and -not ($text[$next] -in @('*', '`', "`n", "`r"))) { $next++ }
        [void]$paragraph.Inlines.Add((New-Object System.Windows.Documents.Run($text.Substring($i, $next - $i))))
        $i = $next
    }
}

function New-FormattedRichTextBox {
    param([string]$Text, [bool]$IsDark)
    $rtb = New-Object System.Windows.Controls.RichTextBox
    $rtb.IsReadOnly = $true
    $rtb.Background = [System.Windows.Media.Brushes]::Transparent
    $rtb.BorderThickness = New-Object System.Windows.Thickness(0)
    $rtb.Padding = New-Object System.Windows.Thickness(0)
    $rtb.Margin = New-Object System.Windows.Thickness(0, 2, 0, 2)
    $rtb.FontFamily = $script:UiFontFamily
    $rtb.FontSize = $script:ChatFontSize
    $rtb.VerticalScrollBarVisibility = "Disabled"
    $rtb.HorizontalScrollBarVisibility = "Disabled"
    $rtb.IsDocumentEnabled = $true
    $rtb.Foreground = Get-Brush2 "Text"
    $rtb.Document = New-Object System.Windows.Documents.FlowDocument
    $rtb.Document.PagePadding = New-Object System.Windows.Thickness(0)
    $par = New-Object System.Windows.Documents.Paragraph
    $par.Margin = New-Object System.Windows.Thickness(0)
    if (-not [string]::IsNullOrEmpty($Text)) { Add-MarkdownInlines -paragraph $par -text $Text -isDark $IsDark }
    [void]$rtb.Document.Blocks.Add($par)
    return $rtb
}

function Parse-MarkdownTableRows {
    param([string]$md)
    $rowsList = @()
    try {
        $lines = @($md -split "`r?`n")
        foreach ($line in $lines) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            if ($line -match '^[\s\|:-]+$') { continue }
            $safeLine = $line.Replace('*', '').Trim()
            if (-not $safeLine.StartsWith('|')) { $safeLine = '|' + $safeLine }
            if (-not $safeLine.EndsWith('|')) { $safeLine = $safeLine + '|' }
            $rawCells = @($safeLine.Split('|'))
            if ($rawCells.Count -ge 3) {
                $cells = @()
                for ($k = 1; $k -lt ($rawCells.Count - 1); $k++) { $cells += $rawCells[$k].Trim() }
                if ($cells.Count -gt 0) { $rowsList += , $cells }
            }
        }
    } catch {}
    return , $rowsList
}

function New-InChatCodeWidget {
    param([string]$Lang, [string]$Code, [bool]$IsDark)
    $outer = New-Object System.Windows.Controls.Border
    $outer.FlowDirection = "LeftToRight"
    $outer.CornerRadius = [System.Windows.CornerRadius]::new(8)
    $outer.BorderThickness = [System.Windows.Thickness]::new(1)
    $outer.Margin = [System.Windows.Thickness]::new(0, 8, 0, 8)
    $outer.Background = Get-Brush2 "CodeBg"
    $outer.BorderBrush = Get-Brush2 "CodeBorder"
    $sp = New-Object System.Windows.Controls.StackPanel
    $topBar = New-Object System.Windows.Controls.Border
    $topBar.Background = Get-Brush2 "CodeHeaderBg"
    $topBar.Padding = [System.Windows.Thickness]::new(10, 6, 10, 6)
    $topBar.CornerRadius = [System.Windows.CornerRadius]::new(7, 7, 0, 0)
    $grid = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = "*"
    $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = "Auto"
    [void]$grid.ColumnDefinitions.Add($c1); [void]$grid.ColumnDefinitions.Add($c2)
    $langLbl = New-Object System.Windows.Controls.TextBlock
    $langLbl.Text = if ([string]::IsNullOrWhiteSpace($Lang)) { "code" } else { $Lang }
    $langLbl.FontFamily = $script:CodeFontFamily; $langLbl.FontSize = 11; $langLbl.FontWeight = "SemiBold"
    $langLbl.Foreground = Get-Brush2 "Accent"; $langLbl.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($langLbl, 0); [void]$grid.Children.Add($langLbl)
    $copyCodeBtn = New-Object System.Windows.Controls.Button
    $copyCodeBtn.Content = "Copy"; $copyCodeBtn.FontSize = 11
    $copyCodeBtn.Padding = [System.Windows.Thickness]::new(8, 2, 8, 2)
    $copyCodeBtn.Background = [System.Windows.Media.Brushes]::Transparent
    $copyCodeBtn.BorderThickness = [System.Windows.Thickness]::new(0)
    $copyCodeBtn.Foreground = Get-Brush2 "TextMuted"; $copyCodeBtn.Cursor = "Hand"; $copyCodeBtn.Tag = $Code
    $copyCodeBtn.Add_Click({
        param($s, $e)
        $e.Handled = $true
        try {
            if ($s.Tag) { [System.Windows.Clipboard]::SetText($s.Tag) | Out-Null }
            $s.Content = "Copied"
            $t = New-Object System.Windows.Threading.DispatcherTimer
            $t.Interval = [TimeSpan]::FromSeconds(1.2)
            $t.Tag = $s
            $t.Add_Tick({
                param($ts, $te)
                try {
                    $ts.Stop()
                    if ($ts.Tag) { $ts.Tag.Content = "Copy" }
                } catch {}
            })
            $t.Start()
        } catch {}
    })
    [System.Windows.Controls.Grid]::SetColumn($copyCodeBtn, 1); [void]$grid.Children.Add($copyCodeBtn)
    $topBar.Child = $grid; [void]$sp.Children.Add($topBar)
    $codeTb = New-Object System.Windows.Controls.TextBox
    $codeTb.Text = $Code; $codeTb.FontFamily = $script:CodeFontFamily; $codeTb.FontSize = $script:CodeFontSize
    $codeTb.IsReadOnly = $true; $codeTb.BorderThickness = [System.Windows.Thickness]::new(0)
    $codeTb.Background = [System.Windows.Media.Brushes]::Transparent
    $codeTb.Foreground = Get-Brush2 "CodeText"
    $codeTb.Padding = [System.Windows.Thickness]::new(12)
    $codeTb.HorizontalScrollBarVisibility = "Auto"; $codeTb.VerticalScrollBarVisibility = "Disabled"
    $codeTb.TextWrapping = "NoWrap"
    [void]$sp.Children.Add($codeTb)
    $outer.Child = $sp
    return $outer
}

function New-InChatTableWidget {
    param([string]$MarkdownTable, [bool]$IsDark)
    $rows = Parse-MarkdownTableRows -md $MarkdownTable
    if ($rows.Count -eq 0) { return (New-FormattedRichTextBox -Text $MarkdownTable -IsDark $IsDark) }
    if ($script:TableRenderMode -eq "DataGrid") {
        try {
            $dt = New-Object System.Data.DataTable
            $headers = @($rows[0])
            for ($c = 0; $c -lt $headers.Count; $c++) {
                $colName = if ([string]::IsNullOrWhiteSpace($headers[$c])) { "Col$($c+1)" } else { $headers[$c] }
                $uniqueName = $colName; $idx = 1
                while ($dt.Columns.Contains($uniqueName)) { $uniqueName = "$colName ($idx)"; $idx++ }
                [void]$dt.Columns.Add($uniqueName)
            }
            for ($r = 1; $r -lt $rows.Count; $r++) {
                $dr = $dt.NewRow(); $cellVals = @($rows[$r])
                for ($c = 0; $c -lt $dt.Columns.Count; $c++) { $dr[$c] = if ($c -lt $cellVals.Count) { $cellVals[$c] } else { "" } }
                [void]$dt.Rows.Add($dr)
            }
            $dg = New-Object System.Windows.Controls.DataGrid
            $dg.ItemsSource = $dt.DefaultView; $dg.IsReadOnly = $true
            $dg.AutoGenerateColumns = $true; $dg.CanUserAddRows = $false
            $dg.CanUserDeleteRows = $false; $dg.CanUserSortColumns = $true
            $dg.HeadersVisibility = "Column"; $dg.GridLinesVisibility = "All"
            $dg.FlowDirection = if ($script:IsRtl) { "RightToLeft" } else { "LeftToRight" }
            $dg.Margin = [System.Windows.Thickness]::new(0, 8, 0, 8)
            $dg.FontFamily = $script:UiFontFamily; $dg.FontSize = [math]::Max(12, $script:ChatFontSize - 1)
            $dg.MaxHeight = 320
            $dg.Background = Get-Brush2 "Bg"; $dg.Foreground = Get-Brush2 "Text"
            $dg.RowBackground = Get-Brush2 "Bg"; $dg.AlternatingRowBackground = Get-Brush2 "BgSecondary"
            $dg.HorizontalGridLinesBrush = Get-Brush2 "Border"; $dg.VerticalGridLinesBrush = Get-Brush2 "Border"
            return $dg
        } catch {}
    }
    $rtb = New-Object System.Windows.Controls.RichTextBox
    $rtb.IsReadOnly = $true; $rtb.Background = [System.Windows.Media.Brushes]::Transparent
    $rtb.BorderThickness = New-Object System.Windows.Thickness(0)
    $rtb.Padding = New-Object System.Windows.Thickness(0)
    $rtb.Margin = New-Object System.Windows.Thickness(0, 8, 0, 8)
    $rtb.FontFamily = $script:UiFontFamily; $rtb.FontSize = [math]::Max(12, $script:ChatFontSize - 1)
    $rtb.VerticalScrollBarVisibility = "Disabled"; $rtb.HorizontalScrollBarVisibility = "Auto"
    $rtb.FlowDirection = if ($script:IsRtl) { "RightToLeft" } else { "LeftToRight" }
    $rtb.Document = New-Object System.Windows.Documents.FlowDocument
    $rtb.Document.PagePadding = New-Object System.Windows.Thickness(0)
    $table = New-Object System.Windows.Documents.Table
    $table.CellSpacing = 0; $table.BorderBrush = Get-Brush2 "Border"
    $table.BorderThickness = New-Object System.Windows.Thickness(1)
    $colCount = $rows[0].Count
    for ($c = 0; $c -lt $colCount; $c++) {
        $col = New-Object System.Windows.Documents.TableColumn
        [void]$table.Columns.Add($col)
    }
    $trg = New-Object System.Windows.Documents.TableRowGroup
    for ($r = 0; $r -lt $rows.Count; $r++) {
        $tr = New-Object System.Windows.Documents.TableRow
        if ($r -eq 0) { $tr.Background = Get-Brush2 "BgTertiary"; $tr.FontWeight = "Bold" }
        elseif ($r % 2 -eq 0) { $tr.Background = Get-Brush2 "BgSecondary" }
        else { $tr.Background = Get-Brush2 "Bg" }
        $cells = @($rows[$r])
        for ($c = 0; $c -lt $colCount; $c++) {
            $val = if ($c -lt $cells.Count) { $cells[$c] } else { "" }
            $p = New-Object System.Windows.Documents.Paragraph((New-Object System.Windows.Documents.Run($val)))
            $p.Margin = New-Object System.Windows.Thickness(0); $p.Foreground = Get-Brush2 "Text"
            $tc = New-Object System.Windows.Documents.TableCell($p)
            $tc.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6)
            $tc.BorderBrush = Get-Brush2 "Border"; $tc.BorderThickness = New-Object System.Windows.Thickness(0.5)
            [void]$tr.Cells.Add($tc)
        }
        [void]$trg.Rows.Add($tr)
    }
    [void]$table.RowGroups.Add($trg); [void]$rtb.Document.Blocks.Add($table)
    return $rtb
}

function Render-SegmentedMessage {
    param([System.Windows.Controls.StackPanel]$BodyPanel, [string]$Text, [bool]$IsDark)
    if ($null -eq $BodyPanel) { return }
    $BodyPanel.Children.Clear()
    if ([string]::IsNullOrEmpty($Text)) {
        [void]$BodyPanel.Children.Add((New-FormattedRichTextBox -Text "" -IsDark $IsDark)); return
    }
    try {
        $matchesList = New-Object System.Collections.ArrayList
        $codeRegex = [regex]'(?s)```([a-zA-Z0-9+#.-]*)[\t ]*\r?\n(.*?)\r?\n?```'
        foreach ($m in $codeRegex.Matches($Text)) {
            [void]$matchesList.Add([PSCustomObject]@{ Start=$m.Index; Length=$m.Length; Type="Code"; Lang=$m.Groups[1].Value.Trim(); Content=$m.Groups[2].Value })
        }
        $tableRegex = [regex]'(?m)^[\t ]*\|.+\|[\t ]*\r?\n[\t ]*\|[\s\-:|]+\|[\t ]*\r?\n((?:^[\t ]*\|.+\|[\t ]*\r?\n?)*)'
        foreach ($m in $tableRegex.Matches($Text)) {
            $overlaps = $false
            foreach ($cm in $matchesList) {
                if ($m.Index -ge $cm.Start -and $m.Index -lt ($cm.Start + $cm.Length)) { $overlaps = $true; break }
            }
            if (-not $overlaps) {
                [void]$matchesList.Add([PSCustomObject]@{ Start=$m.Index; Length=$m.Length; Type="Table"; Lang=""; Content=$m.Value.Trim() })
            }
        }
        $sorted = @($matchesList | Sort-Object Start)
        $cursor = 0
        foreach ($seg in $sorted) {
            if ($seg.Start -gt $cursor) {
                $beforeText = $Text.Substring($cursor, $seg.Start - $cursor).Trim("`r", "`n")
                if (-not [string]::IsNullOrWhiteSpace($beforeText)) { [void]$BodyPanel.Children.Add((New-FormattedRichTextBox -Text $beforeText -IsDark $IsDark)) }
            }
            if ($seg.Type -eq "Code") { [void]$BodyPanel.Children.Add((New-InChatCodeWidget -Lang $seg.Lang -Code $seg.Content -IsDark $IsDark)) }
            elseif ($seg.Type -eq "Table") { [void]$BodyPanel.Children.Add((New-InChatTableWidget -MarkdownTable $seg.Content -IsDark $IsDark)) }
            $cursor = $seg.Start + $seg.Length
        }
        if ($cursor -lt $Text.Length) {
            $afterText = $Text.Substring($cursor).Trim("`r", "`n")
            if (-not [string]::IsNullOrWhiteSpace($afterText)) { [void]$BodyPanel.Children.Add((New-FormattedRichTextBox -Text $afterText -IsDark $IsDark)) }
        }
    } catch {
        $BodyPanel.Children.Clear()
        [void]$BodyPanel.Children.Add((New-FormattedRichTextBox -Text $Text -IsDark $IsDark))
    }
}

# ==================== UI Helpers ====================
function Show-EmptyState {
    $script:ChatPanel.Children.Clear()
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.HorizontalAlignment = "Center"; $sp.VerticalAlignment = "Center"
    $sp.Margin = New-Object System.Windows.Thickness(0, 100, 0, 0)
    $title = New-Object System.Windows.Controls.TextBlock
    $title.Text = "How can I help you today?"
    $title.FontFamily = $script:UiFontFamily
    $title.FontSize = 22; $title.FontWeight = "SemiBold"
    $title.HorizontalAlignment = "Center"
    $title.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $title.Foreground = Get-Brush2 "Text"
    $sub = New-Object System.Windows.Controls.TextBlock
    $sub.Text = "Ask anything, drag and drop files, or paste code."
    $sub.FontFamily = $script:UiFontFamily
    $sub.FontSize = 13; $sub.HorizontalAlignment = "Center"
    $sub.Foreground = Get-Brush2 "TextMuted"
    [void]$sp.Children.Add($title); [void]$sp.Children.Add($sub)
    [void]$script:ChatPanel.Children.Add($sp)
}

function Show-TypingIndicator {
    $border = New-Object System.Windows.Controls.Border
    $border.Background = Get-Brush2 "AiBubble"
    $border.BorderBrush = Get-Brush2 "AiBorder"
    $border.BorderThickness = 1
    $border.CornerRadius = [System.Windows.CornerRadius]::new(12)
    $border.Padding = [System.Windows.Thickness]::new(14, 10, 14, 10)
    $border.Margin = [System.Windows.Thickness]::new(0, 6, 0, 6)
    $dots = New-Object System.Windows.Controls.TextBlock
    $dots.Text = "..." ; $dots.FontSize = 14; $dots.Foreground = Get-Brush2 "TextMuted"
    $border.Child = $dots
    [void]$script:ChatPanel.Children.Add($border)
    if (-not $script:UserIsScrollingUp -and $null -ne $script:ChatScroll) { try { $script:ChatScroll.ScrollToEnd() } catch {} }
    $script:TypingDotsRef = $dots; $script:TypingFrame = 0
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(400)
    $timer.Add_Tick({
        try {
            $script:TypingFrame = ($script:TypingFrame + 1) % 3
            if ($script:TypingFrame -eq 0) { $script:TypingDotsRef.Text = "." }
            elseif ($script:TypingFrame -eq 1) { $script:TypingDotsRef.Text = ".." }
            else { $script:TypingDotsRef.Text = "..." }
        } catch {}
    })
    $timer.Start()
    return @{ Border = $border; Timer = $timer }
}

# ==================== Bubble Builder ====================
function New-MessageBubble {
    param([string]$Sender, [string]$Text, [string]$LightColor, [string]$DarkColor, [hashtable]$Entry = $null, [string]$Role = "")
    $border = New-Object System.Windows.Controls.Border
    $border.CornerRadius = [System.Windows.CornerRadius]::new(12)
    $border.Padding = [System.Windows.Thickness]::new(14, 10, 14, 10)
    $border.Margin = [System.Windows.Thickness]::new(0, 6, 0, 6)
    $border.BorderThickness = [System.Windows.Thickness]::new(1)
    if ($Role -eq "user") { $border.Background = Get-Brush2 "UserBubble"; $border.BorderBrush = Get-Brush2 "UserBorder" }
    elseif ($Role -eq "assistant") { $border.Background = Get-Brush2 "AiBubble"; $border.BorderBrush = Get-Brush2 "AiBorder" }
    else { $border.Background = if ($script:IsDarkMode) { Brush $DarkColor } else { Brush $LightColor }; $border.BorderBrush = Get-Brush2 "Border" }
    $shadow = New-Object System.Windows.Media.Effects.DropShadowEffect
    $shadow.BlurRadius = 8; $shadow.Opacity = if ($script:IsDarkMode) { 0.15 } else { 0.06 }
    $shadow.ShadowDepth = 1; $shadow.Direction = 270
    $border.Effect = $shadow
    $outerStack = New-Object System.Windows.Controls.StackPanel
    $headerRow = New-Object System.Windows.Controls.StackPanel
    $headerRow.Orientation = "Horizontal"; $headerRow.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $lbl = New-Object System.Windows.Controls.TextBlock
    $lbl.Text = $Sender; $lbl.FontFamily = $script:UiFontFamily; $lbl.FontWeight = "SemiBold"; $lbl.FontSize = 12
    $lbl.Foreground = Get-Brush2 "TextMuted"; $lbl.VerticalAlignment = "Center"
    [void]$headerRow.Children.Add($lbl)
    $bodyPanel = New-Object System.Windows.Controls.StackPanel
    $actionPanel = New-Object System.Windows.Controls.StackPanel
    $actionPanel.Orientation = "Horizontal"; $actionPanel.Opacity = 0
    $actionPanel.Margin = New-Object System.Windows.Thickness(8, 0, 0, 0)
    $btnCopy = New-Object System.Windows.Controls.Button
    $btnCopy.Content = "Copy"; $btnCopy.Height = 22
    $btnCopy.Padding = New-Object System.Windows.Thickness(8, 0, 8, 0)
    $btnCopy.Background = [System.Windows.Media.Brushes]::Transparent
    $btnCopy.BorderThickness = New-Object System.Windows.Thickness(0)
    $btnCopy.Foreground = Get-Brush2 "TextMuted"; $btnCopy.Cursor = "Hand"
    $btnCopy.ToolTip = "Copy full message"; $btnCopy.FontSize = 11
    $btnCopy.Tag = @{ Entry = $Entry; Fallback = $Text }
    $btnCopy.Add_Click({
        param($s, $e); $e.Handled = $true
        try {
            $data = $s.Tag
            $copyText = if ($data.Entry -and $data.Entry.content) { $data.Entry.content } else { $data.Fallback }
            if (-not [string]::IsNullOrEmpty($copyText)) {
                [System.Windows.Clipboard]::SetText($copyText) | Out-Null
                $s.Content = "Copied"
                $t = New-Object System.Windows.Threading.DispatcherTimer
                $t.Interval = [TimeSpan]::FromSeconds(1.2)
                $t.Tag = $s
                $t.Add_Tick({
                    param($ts, $te)
                    try {
                        $ts.Stop()
                        if ($ts.Tag) { $ts.Tag.Content = "Copy" }
                    } catch {}
                })
                $t.Start()
            }
        } catch {}
    })
    $btnCopy.Add_MouseEnter({ param($s, $e) $s.Foreground = Get-Brush2 "Accent" })
    $btnCopy.Add_MouseLeave({ param($s, $e) $s.Foreground = Get-Brush2 "TextMuted" })
    [void]$actionPanel.Children.Add($btnCopy)
    if ($null -ne $Entry) {
        if ($Role -eq "assistant") {
            $btnRegen = New-Object System.Windows.Controls.Button
            $btnRegen.Content = "Regen"; $btnRegen.Height = 22
            $btnRegen.Padding = New-Object System.Windows.Thickness(8, 0, 8, 0)
            $btnRegen.Background = [System.Windows.Media.Brushes]::Transparent
            $btnRegen.BorderThickness = New-Object System.Windows.Thickness(0)
            $btnRegen.Foreground = Get-Brush2 "TextMuted"; $btnRegen.Cursor = "Hand"
            $btnRegen.FontSize = 11; $btnRegen.ToolTip = "Regenerate response"; $btnRegen.Tag = $Entry
            $btnRegen.Add_MouseEnter({ param($s, $e) $s.Foreground = Get-Brush2 "Accent" })
            $btnRegen.Add_MouseLeave({ param($s, $e) $s.Foreground = Get-Brush2 "TextMuted" })
            $btnRegen.Add_Click({
                param($s, $e); $e.Handled = $true
                try {
                    if ($script:IsBusy) { return }
                    $targetEntry = $s.Tag; if ($null -eq $targetEntry) { return }
                    $idx = -1
                    for ($i = 0; $i -lt $script:ChatHistory.Count; $i++) {
                        if ([object]::ReferenceEquals($script:ChatHistory[$i], $targetEntry)) { $idx = $i; break }
                    }
                    if ($idx -lt 0) { return }
                    $uIdx = -1
                    for ($k = $idx - 1; $k -ge 0; $k--) { if ($script:ChatHistory[$k].role -eq "user") { $uIdx = $k; break } }
                    if ($uIdx -lt 0) { return }
                    $userMsg = $script:ChatHistory[$uIdx]
                    while ($script:ChatHistory.Count -gt $uIdx) { $script:ChatHistory.RemoveAt($script:ChatHistory.Count - 1) }
                    $script:VisibleMessages.Clear()
                    foreach ($m in $script:ChatHistory) { [void]$script:VisibleMessages.Add($m) }
                    Rebuild-ChatUI
                    $disp = if ($userMsg.display) { $userMsg.display } else { $userMsg.content }
                    Send-ChatMessage -UserEntry $userMsg -DisplayText $disp
                } catch {}
            })
            [void]$actionPanel.Children.Add($btnRegen)
        } elseif ($Role -eq "user") {
            $btnEdit = New-Object System.Windows.Controls.Button
            $btnEdit.Content = "Edit"; $btnEdit.Height = 22
            $btnEdit.Padding = New-Object System.Windows.Thickness(8, 0, 8, 0)
            $btnEdit.Background = [System.Windows.Media.Brushes]::Transparent
            $btnEdit.BorderThickness = New-Object System.Windows.Thickness(0)
            $btnEdit.Foreground = Get-Brush2 "TextMuted"; $btnEdit.Cursor = "Hand"
            $btnEdit.FontSize = 11; $btnEdit.ToolTip = "Edit and Resend"; $btnEdit.Tag = $Entry
            $btnEdit.Add_MouseEnter({ param($s, $e) $s.Foreground = Get-Brush2 "Accent" })
            $btnEdit.Add_MouseLeave({ param($s, $e) $s.Foreground = Get-Brush2 "TextMuted" })
            $btnEdit.Add_Click({
                param($s, $e); $e.Handled = $true
                try {
                    if ($script:IsBusy) { return }
                    $targetEntry = $s.Tag; if ($null -eq $targetEntry) { return }
                    $idx = -1
                    for ($i = 0; $i -lt $script:ChatHistory.Count; $i++) {
                        if ([object]::ReferenceEquals($script:ChatHistory[$i], $targetEntry)) { $idx = $i; break }
                    }
                    if ($idx -lt 0) { return }
                    while ($script:ChatHistory.Count -gt $idx) { $script:ChatHistory.RemoveAt($script:ChatHistory.Count - 1) }
                    $script:VisibleMessages.Clear()
                    foreach ($m in $script:ChatHistory) { [void]$script:VisibleMessages.Add($m) }
                    Rebuild-ChatUI
                    $editContent = if ($targetEntry.ContainsKey("display") -and -not [string]::IsNullOrEmpty($targetEntry.display)) { $targetEntry.display } else { $targetEntry.content }
                    $script:InputBox.Text = $editContent
                    $script:InputBox.CaretIndex = $script:InputBox.Text.Length
                    $script:InputBox.Focus() | Out-Null
                } catch {}
            })
            [void]$actionPanel.Children.Add($btnEdit)
        }
    }
    [void]$headerRow.Children.Add($actionPanel)
    $border.Tag = @{ BodyPanel = $bodyPanel; Entry = $Entry; RawText = $Text; ActionPanel = $actionPanel }
    $border.Add_MouseEnter({
        param($s, $e)
        try { if ($s.Tag -and $s.Tag.ActionPanel) { $s.Tag.ActionPanel.Opacity = 1 } } catch {}
    })
    $border.Add_MouseLeave({
        param($s, $e)
        try { if ($s.Tag -and $s.Tag.ActionPanel) { $s.Tag.ActionPanel.Opacity = 0 } } catch {}
    })
    [void]$outerStack.Children.Add($headerRow); [void]$outerStack.Children.Add($bodyPanel)
    $border.Child = $outerStack
    [void]$script:ChatPanel.Children.Add($border)
    if ($Role -eq "assistant" -and -not [string]::IsNullOrEmpty($Text)) {
        Render-SegmentedMessage -BodyPanel $bodyPanel -Text $Text -IsDark $script:IsDarkMode
        $rtb = $null
    } else {
        $rtb = New-FormattedRichTextBox -Text $Text -IsDark $script:IsDarkMode
        [void]$bodyPanel.Children.Add($rtb)
    }
    if (-not $script:UserIsScrollingUp -and $null -ne $script:ChatScroll) { try { $script:ChatScroll.ScrollToEnd() } catch {} }
    if ($Sender -eq "Assistant") {
        $border.Cursor = [System.Windows.Input.Cursors]::Hand
        $border.Add_MouseLeftButtonDown({
            param($s, $e)
            $src = $e.OriginalSource
            while ($src -and $src -ne $s) {
                if ($src -is [System.Windows.Controls.Primitives.ButtonBase] -or $src -is [System.Windows.Controls.DataGrid]) { return }
                try { $src = [System.Windows.Media.VisualTreeHelper]::GetParent($src) } catch { break }
            }
            if ($script:IsBusy) { return }
            try {
                foreach ($b in $script:AllBubbles) {
                    if ($b -is [System.Windows.Controls.Border]) { $b.BorderBrush = Get-Brush2 "AiBorder"; $b.BorderThickness = 1 }
                }
                $s.BorderBrush = Get-Brush2 "Accent"; $s.BorderThickness = 2
                $bubbleData = $s.Tag
                $rawMd = if ($bubbleData.Entry -and $bubbleData.Entry.content) { $bubbleData.Entry.content } else { $bubbleData.RawText }
                if (-not [string]::IsNullOrWhiteSpace($rawMd)) { Extract-CodePreview -Text $rawMd }
            } catch {}
        })
        [void]$script:AllBubbles.Add($border)
    }
    return @{ Border = $border; BodyPanel = $bodyPanel; RichTextBox = $rtb }
}

# ==================== Direction, Typography & Full Theme ====================
function Apply-Typography {
    try {
        if ($script:Window) { $script:Window.FontFamily = $script:UiFontFamily }
        if ($script:InputBox) {
            $script:InputBox.FontFamily = $script:UiFontFamily
            $script:InputBox.FontSize = $script:ChatFontSize
        }
    } catch {}
}

function Set-Direction {
    param([bool]$Rtl)
    try {
        $script:IsRtl = $Rtl
        if ($Rtl) {
            if ($script:ChatPanel) { $script:ChatPanel.FlowDirection = "RightToLeft" }
            if ($script:InputBox) { $script:InputBox.FlowDirection = "RightToLeft" }
            if ($script:HeaderDirBtn) { $script:HeaderDirBtn.Content = "RTL" }
            if ($script:DirectionBtn) { $script:DirectionBtn.Content = "Toggle Text Direction (Currently: RTL)" }
        } else {
            if ($script:ChatPanel) { $script:ChatPanel.FlowDirection = "LeftToRight" }
            if ($script:InputBox) { $script:InputBox.FlowDirection = "LeftToRight" }
            if ($script:HeaderDirBtn) { $script:HeaderDirBtn.Content = "LTR" }
            if ($script:DirectionBtn) { $script:DirectionBtn.Content = "Toggle Text Direction (Currently: LTR)" }
        }
        if ($script:VisibleMessages.Count -gt 0) { Rebuild-ChatUI }
    } catch { Write-SessionLog "Set-Direction error: $($_.Exception.Message)" "ERROR" }
}

function Apply-ThemeVisuals {
    if ($null -eq $script:Window -or $null -eq $script:Palette) { return }
    $bgWindow  = Get-Brush2 "BgSecondary"
    $bgChat    = Get-Brush2 "Bg"
    $border    = Get-Brush2 "Border"
    $fgInput   = Get-Brush2 "Text"
    $headerBg  = Get-Brush2 "HeaderBg"
    $mutedFg   = Get-Brush2 "TextMuted"
    $subtleFg  = Get-Brush2 "TextSubtle"
    $btnBg     = Get-Brush2 "BtnBg"
    $btnFg     = Get-Brush2 "BtnText"

    $script:Window.Background = $bgWindow
    if ($script:HeaderBar) { $script:HeaderBar.Background = $headerBg; $script:HeaderBar.BorderBrush = $border }
    if ($script:BrandTitleText) { $script:BrandTitleText.Foreground = $fgInput }
    foreach ($hb in @($script:MenuFileBtn, $script:MenuOllamaBtn, $script:MenuSettingsBtn, $script:MenuClearBtn)) {
        if ($hb) { $hb.Foreground = $mutedFg; $hb.Background = [System.Windows.Media.Brushes]::Transparent }
    }
    if ($script:HeaderModelLabel) { $script:HeaderModelLabel.Foreground = $mutedFg }
    if ($script:HeaderThemeBtn) {
        $script:HeaderThemeBtn.Content = if ($script:IsDarkMode) { "Light" } else { "Dark" }
        $script:HeaderThemeBtn.Foreground = $mutedFg
        $script:HeaderThemeBtn.BorderBrush = $border
    }
    if ($script:HeaderDirBtn) {
        $script:HeaderDirBtn.Foreground = $mutedFg
        $script:HeaderDirBtn.BorderBrush = $border
    }

    if ($script:ChatContainerBorder) { $script:ChatContainerBorder.Background = $bgChat; $script:ChatContainerBorder.BorderBrush = $border }
    if ($script:MainSplitter) { $script:MainSplitter.Background = $border }
    if ($script:CodePreviewBorder) { $script:CodePreviewBorder.Background = $bgWindow }
    if ($script:PreviewCardBorder) { $script:PreviewCardBorder.Background = $bgChat; $script:PreviewCardBorder.BorderBrush = $border }
    if ($script:PreviewHeaderTitle) { $script:PreviewHeaderTitle.Foreground = $mutedFg }
    foreach ($pb in @($script:OpenPreviewButton, $script:SavePreviewButton, $script:SaveAllButton)) {
        if ($pb) { $pb.Background = $btnBg; $pb.Foreground = $btnFg }
    }
    Switch-PreviewViewMode $script:PreviewViewMode

    if ($script:InputBarBorder) { $script:InputBarBorder.Background = $bgChat; $script:InputBarBorder.BorderBrush = $border }
    if ($script:InputWrapperBorder) { $script:InputWrapperBorder.Background = $bgWindow; $script:InputWrapperBorder.BorderBrush = $border }
    if ($script:InputBox) { $script:InputBox.Foreground = $fgInput; $script:InputBox.CaretBrush = $fgInput }
    if ($script:AttachButton) { $script:AttachButton.Background = $bgWindow; $script:AttachButton.Foreground = $mutedFg; $script:AttachButton.BorderBrush = $border }
    if ($script:SendButton) { $script:SendButton.Background = Get-Brush2 "Accent" }
    if ($script:FileIndicatorBorder) { $script:FileIndicatorBorder.Background = Get-Brush2 "AccentSoft"; $script:FileIndicatorBorder.BorderBrush = Get-Brush2 "UserBorder" }
    if ($script:FileIndicatorText) { $script:FileIndicatorText.Foreground = Get-Brush2 "AccentText" }
    if ($script:InputHintText) { $script:InputHintText.Foreground = $subtleFg }

    if ($script:StatusBarBorder) { $script:StatusBarBorder.Background = $bgWindow; $script:StatusBarBorder.BorderBrush = $border }
    if ($script:StatsLabel) { $script:StatsLabel.Foreground = $subtleFg }
    if ($script:StatusLabel) { $script:StatusLabel.Foreground = $mutedFg }

    foreach ($p in @($script:FilePopup, $script:OllamaPopup, $script:SettingsPopup)) {
        try {
            $popupBorder = $p.Child
            if ($popupBorder) {
                $popupBorder.Background = $bgChat
                $popupBorder.BorderBrush = $border
                foreach ($child in $popupBorder.Child.Children) {
                    if ($child -is [System.Windows.Controls.Button]) { $child.Foreground = $fgInput }
                }
            }
        } catch {}
    }
}

function Apply-CodePreviewVisibility {
    if ($script:ShowCodePreview) {
        $script:CodePreviewBorder.Visibility = "Visible"
        $script:MainSplitter.Visibility = "Visible"
        $script:MainContentGrid.ColumnDefinitions[2].Width = New-Object System.Windows.GridLength(460)
    } else {
        $script:CodePreviewBorder.Visibility = "Collapsed"
        $script:MainSplitter.Visibility = "Collapsed"
        $script:MainContentGrid.ColumnDefinitions[2].Width = New-Object System.Windows.GridLength(0)
    }
}

function Toggle-Theme {
    try {
        $script:IsDarkMode = -not $script:IsDarkMode
        Apply-ThemeVisuals
        if ($script:ThemeButton) {
            $script:ThemeButton.Content = if ($script:IsDarkMode) { "Toggle Theme (Currently: Dark)" } else { "Toggle Theme (Currently: Light)" }
        }
        if ($script:VisibleMessages.Count -gt 0) { Rebuild-ChatUI } else { Show-EmptyState }
        if (-not [string]::IsNullOrWhiteSpace($script:CurrentAssistantText)) { Extract-CodePreview -Text $script:CurrentAssistantText }
        Save-AppSettings
    } catch { Write-SessionLog "Toggle-Theme error: $($_.Exception.Message)" "ERROR" }
}

function Toggle-CodePreview {
    $script:ShowCodePreview = -not $script:ShowCodePreview
    Apply-CodePreviewVisibility
    Save-AppSettings
}

# ==================== Secondary Dialog Theme Helper ====================
function Apply-DialogTheme {
    param([System.Windows.Window]$Win)
    if ($null -eq $Win) { return }
    $Win.Background = Get-Brush2 "BgSecondary"
    $Win.Foreground = Get-Brush2 "Text"
    $Win.FontFamily = $script:UiFontFamily
    $Win.FlowDirection = if ($script:IsRtl) { "RightToLeft" } else { "LeftToRight" }

    $queue = New-Object System.Collections.Queue
    $queue.Enqueue($Win)
    while ($queue.Count -gt 0) {
        $el = $queue.Dequeue()
        if ($el -is [System.Windows.Controls.TextBlock]) { $el.Foreground = Get-Brush2 "Text" }
        elseif ($el -is [System.Windows.Controls.CheckBox]) { $el.Foreground = Get-Brush2 "Text" }
        elseif ($el -is [System.Windows.Controls.TextBox]) {
            $el.Background = Get-Brush2 "Bg"; $el.Foreground = Get-Brush2 "Text"
            $el.CaretBrush = Get-Brush2 "Text"; $el.BorderBrush = Get-Brush2 "Border"
        }
        elseif ($el -is [System.Windows.Controls.TabControl]) {
            $el.Background = Get-Brush2 "Bg"; $el.BorderBrush = Get-Brush2 "Border"
        }
        elseif ($el -is [System.Windows.Controls.TabItem]) {
            $el.Foreground = Get-Brush2 "Text"
        }
        elseif ($el -is [System.Windows.Controls.Border] -and $el.Name -ne "") {
            $el.Background = Get-Brush2 "Bg"; $el.BorderBrush = Get-Brush2 "Border"
        }

        if ($el -is [System.Windows.Controls.ContentControl] -and $el.Content -is [System.Windows.DependencyObject]) {
            $queue.Enqueue($el.Content)
        } elseif ($el -is [System.Windows.Controls.Decorator] -and $el.Child -is [System.Windows.DependencyObject]) {
            $queue.Enqueue($el.Child)
        } elseif ($el -is [System.Windows.Controls.Panel]) {
            foreach ($ch in $el.Children) { $queue.Enqueue($ch) }
        } elseif ($el -is [System.Windows.Controls.ItemsControl]) {
            foreach ($it in $el.Items) {
                if ($it -is [System.Windows.DependencyObject]) { $queue.Enqueue($it) }
            }
        }
    }
}

# ==================== Table HTML & Preview ====================
function Convert-MarkdownToHtmlTable {
    param([string]$md)
    $rows = Parse-MarkdownTableRows -md $md
    if ($rows.Count -eq 0) { return "<html><body><p>Could not parse table.</p></body></html>" }
    $bg = Get-Color "Bg"; $fg = Get-Color "Text"
    $thBg = Get-Color "BgTertiary"; $bd = Get-Color "Border"
    $dir = if ($script:IsRtl) { "rtl" } else { "ltr" }
    $align = if ($script:IsRtl) { "right" } else { "left" }
    $html = "<!DOCTYPE html><html dir='$dir'><head><meta charset='utf-8'><meta http-equiv='X-UA-Compatible' content='IE=edge'><style>body{font-family:'$($script:UiFontFamily)',Tahoma,sans-serif;background:$bg;color:$fg;padding:15px;}table{border-collapse:collapse;width:100%;}th,td{border:1px solid $bd;padding:10px;text-align:$align;}th{background-color:$thBg;font-weight:bold;}</style></head><body><table>"
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $tag = if ($i -eq 0) { "th" } else { "td" }
        $html += "<tr>"
        foreach ($cell in $rows[$i]) {
            $safe = $cell.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;")
            $html += "<$tag>$safe</$tag>"
        }
        $html += "</tr>"
    }
    $html += "</table></body></html>"
    return $html
}

function Switch-PreviewViewMode {
    param([string]$Mode)
    $script:PreviewViewMode = $Mode
    if ($Mode -eq "Web") {
        $script:ViewWebBtn.Background = Get-Brush2 "Accent"; $script:ViewWebBtn.Foreground = [System.Windows.Media.Brushes]::White
        $script:ViewSourceBtn.Background = Get-Brush2 "BtnBg"; $script:ViewSourceBtn.Foreground = Get-Brush2 "BtnText"
    } else {
        $script:ViewSourceBtn.Background = Get-Brush2 "Accent"; $script:ViewSourceBtn.Foreground = [System.Windows.Media.Brushes]::White
        $script:ViewWebBtn.Background = Get-Brush2 "BtnBg"; $script:ViewWebBtn.Foreground = Get-Brush2 "BtnText"
    }
    foreach ($tab in $script:CodePreviewTabs.Items) {
        $tag = $tab.Tag; if (-not $tag) { continue }
        if ($Mode -eq "Web" -and $tag.WebBrowser) { $tab.Content = $tag.WebBrowser }
        elseif ($tag.TextBox) { $tab.Content = $tag.TextBox }
    }
}

$script:ViewSourceBtn.Add_Click({ Switch-PreviewViewMode "Code" })
$script:ViewWebBtn.Add_Click({ Switch-PreviewViewMode "Web" })

function Clear-PreviewTabsSafely {
    if ($null -eq $script:CodePreviewTabs) { return }
    try {
        foreach ($tab in @($script:CodePreviewTabs.Items)) {
            try {
                if ($tab -and $tab.Tag -and $tab.Tag.WebBrowser) {
                    $tab.Tag.WebBrowser.Dispose()
                }
            } catch {}
        }
        $script:CodePreviewTabs.Items.Clear()
    } catch {}
}

function Extract-CodePreview {
    param([string]$Text = $script:CurrentAssistantText)
    if ([string]::IsNullOrWhiteSpace($Text)) { Clear-PreviewTabsSafely; return }
    try {
        Clear-PreviewTabsSafely
        $blocks = New-Object System.Collections.ArrayList
        $codeRegex = [regex]'(?s)```([a-zA-Z0-9+#.-]*)[\t ]*\r?\n(.*?)\r?\n?```'
        foreach ($m in $codeRegex.Matches($Text)) {
            $lang = $m.Groups[1].Value.Trim(); if ([string]::IsNullOrWhiteSpace($lang)) { $lang = "text" }
            [void]$blocks.Add([PSCustomObject]@{ Start=$m.Index; Length=$m.Length; Type="Code"; Lang=$lang; Content=$m.Groups[2].Value })
        }
        $tableRegex = [regex]'(?m)^[\t ]*\|.+\|[\t ]*\r?\n[\t ]*\|[\s\-:|]+\|[\t ]*\r?\n((?:^[\t ]*\|.+\|[\t ]*\r?\n?)*)'
        foreach ($m in $tableRegex.Matches($Text)) {
            $overlaps = $false
            foreach ($cm in $blocks) {
                if ($m.Index -ge $cm.Start -and $m.Index -lt ($cm.Start + $cm.Length)) { $overlaps = $true; break }
            }
            if (-not $overlaps) {
                [void]$blocks.Add([PSCustomObject]@{ Start=$m.Index; Length=$m.Length; Type="Table"; Lang=""; Content=$m.Value.Trim() })
            }
        }
        $sorted = @($blocks | Sort-Object Start)
        foreach ($block in $sorted) {
            $tab = New-Object System.Windows.Controls.TabItem
            $tb = New-Object System.Windows.Controls.TextBox
            $tb.FontFamily = $script:CodeFontFamily; $tb.FontSize = $script:CodeFontSize
            $tb.IsReadOnly = $true; $tb.AcceptsReturn = $true
            $tb.TextWrapping = "NoWrap"; $tb.VerticalScrollBarVisibility = "Auto"
            $tb.HorizontalScrollBarVisibility = "Auto"; $tb.Padding = "8"
            $tb.FlowDirection = "LeftToRight"
            $tb.Background = Get-Brush2 "CodeBg"; $tb.Foreground = Get-Brush2 "CodeText"
            $wb = $null; $htmlForWeb = ""
            if ($block.Type -eq "Code") {
                $tab.Header = "Code ($($block.Lang))"; $tb.Text = $block.Content
                $isWebRenderable = ($block.Lang -match 'html|htm|svg') -or ($block.Content -match '<html|<body|<!DOCTYPE|<svg|<div|<table|<style')
                if ($isWebRenderable) {
                    $htmlForWeb = if ($block.Content -match '<html|<!DOCTYPE') { $block.Content }
                    else { "<!DOCTYPE html><html><head><meta charset='utf-8'><meta http-equiv='X-UA-Compatible' content='IE=edge'></head><body>$($block.Content)</body></html>" }
                }
            } else {
                $tab.Header = "Table"; $htmlForWeb = Convert-MarkdownToHtmlTable -md $block.Content; $tb.Text = $htmlForWeb
            }
            if (-not [string]::IsNullOrEmpty($htmlForWeb)) {
                try { $wb = New-Object System.Windows.Controls.WebBrowser; $wb.NavigateToString($htmlForWeb) } catch { $wb = $null }
            }
            $tab.Tag = @{ Type=$block.Type; Lang=$block.Lang; Raw=$block.Content; Html=$htmlForWeb; TextBox=$tb; WebBrowser=$wb }
            if ($script:PreviewViewMode -eq "Web" -and $null -ne $wb) { $tab.Content = $wb } else { $tab.Content = $tb }
            [void]$script:CodePreviewTabs.Items.Add($tab)
        }
        if ($script:CodePreviewTabs.Items.Count -gt 0) { $script:CodePreviewTabs.SelectedIndex = 0 }
    } catch {}
}

function Get-ActiveContent {
    if ($script:CodePreviewTabs.Items.Count -eq 0) { return $null }
    $tab = $script:CodePreviewTabs.SelectedItem; if (-not $tab) { return $null }
    return $tab.Tag
}

function Open-CodePreview {
    $content = Get-ActiveContent; if (-not $content) { return }
    try {
        if ($content.Type -eq "Table") {
            $temp = [System.IO.Path]::GetTempFileName().Replace(".tmp", ".html")
            [System.IO.File]::WriteAllText($temp, $content.Html, [System.Text.Encoding]::UTF8)
            Start-Process $temp
        } else {
            $isBrowser = ($content.Lang -match 'html|htm|svg|xml|javascript|js|css') -or ($content.Raw -match '<html|<body|<!DOCTYPE|<svg|<script')
            if ($isBrowser) {
                $ext = if ($content.Raw -match '<svg') { ".svg" } else { ".html" }
                $temp = [System.IO.Path]::GetTempFileName().Replace(".tmp", $ext)
                [System.IO.File]::WriteAllText($temp, $content.Raw, [System.Text.Encoding]::UTF8)
                Start-Process $temp
            } else {
                $temp = [System.IO.Path]::GetTempFileName().Replace(".tmp", ".txt")
                [System.IO.File]::WriteAllText($temp, $content.Raw, [System.Text.Encoding]::UTF8)
                Start-Process notepad.exe -ArgumentList $temp
            }
        }
    } catch {}
}

function Save-CodePreview {
    $content = Get-ActiveContent; if (-not $content) { return }
    try {
        $dlg = New-Object Microsoft.Win32.SaveFileDialog
        if ($content.Type -eq "Table") {
            $dlg.Filter = "HTML Files (*.html)|*.html|All Files (*.*)|*.*"
            $dlg.FileName = "Table_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
            if ($dlg.ShowDialog()) {
                [System.IO.File]::WriteAllText($dlg.FileName, $content.Html, [System.Text.Encoding]::UTF8)
                Show-OpenFileDialog -Message "Saved to:`n$($dlg.FileName)" -FilePath $dlg.FileName
            }
        } else {
            $dlg.Filter = "Text Files (*.txt)|*.txt|HTML Files (*.html)|*.html|All Files (*.*)|*.*"
            $dlg.FileName = "Code_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
            if ($content.Raw -match '<html|<body|<!DOCTYPE') { $dlg.FilterIndex = 2 }
            if ($dlg.ShowDialog()) {
                [System.IO.File]::WriteAllText($dlg.FileName, $content.Raw, [System.Text.Encoding]::UTF8)
                Show-OpenFileDialog -Message "Saved to:`n$($dlg.FileName)" -FilePath $dlg.FileName
            }
        }
    } catch {}
}

function Save-AllCode {
    if ($script:CodePreviewTabs.Items.Count -eq 0) { return }
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Folder to save all blocks"
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $i = 1
        try {
            foreach ($tab in $script:CodePreviewTabs.Items) {
                $content = $tab.Tag; if (-not $content) { continue }
                if ($content.Type -eq "Table") {
                    $file = Join-Path $dlg.SelectedPath "Block_$($i)_Table.html"
                    [System.IO.File]::WriteAllText($file, $content.Html, [System.Text.Encoding]::UTF8)
                } else {
                    $ext = if ($content.Raw -match '<html|<body|<!DOCTYPE') { ".html" } else { ".txt" }
                    $file = Join-Path $dlg.SelectedPath "Block_$($i)_Code$ext"
                    [System.IO.File]::WriteAllText($file, $content.Raw, [System.Text.Encoding]::UTF8)
                }
                $i++
            }
            Show-OpenFileDialog -Message "All blocks saved to:`n$($dlg.SelectedPath)" -FilePath $dlg.SelectedPath
        } catch {}
    }
}

function Save-SessionLog {
    if ($script:SessionLog.Count -eq 0) { [System.Windows.MessageBox]::Show("No log data.", "Info") | Out-Null; return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = "Log Files (*.txt)|*.txt"
    $dlg.FileName = "OllamaLog_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    if ($dlg.ShowDialog()) {
        [System.IO.File]::WriteAllLines($dlg.FileName, $script:SessionLog, [System.Text.UTF8Encoding]::new($false))
        Show-OpenFileDialog -Message "Log saved to:`n$($dlg.FileName)" -FilePath $dlg.FileName
    }
}

# ==================== Ollama Control ====================
function Start-OllamaServer {
    if ($script:IsBusy) { return }
    if (Test-OllamaPort) { Update-OllamaStatus | Out-Null; return }
    $ollamaCmd = Get-Command ollama -ErrorAction SilentlyContinue
    if (-not $ollamaCmd) { [System.Windows.MessageBox]::Show("Ollama executable not found in PATH.", "Error") | Out-Null; return }
    $script:IsBusy = $true
    Set-StatusUi "starting" "Starting Ollama..."
    if ($script:StartOllamaBtn) { $script:StartOllamaBtn.IsEnabled = $false }
    try { $script:OllamaProcess = Start-Process -FilePath $ollamaCmd.Source -ArgumentList "serve" -WindowStyle Hidden -PassThru }
    catch {
        [System.Windows.MessageBox]::Show("Failed: $($_.Exception.Message)", "Error") | Out-Null
        Set-StatusUi "stopped" "Start failed"
        if ($script:StartOllamaBtn) { $script:StartOllamaBtn.IsEnabled = $true }
        $script:IsBusy = $false; return
    }
    $script:StartPs = [PowerShell]::Create()
    [void]$script:StartPs.AddScript({
        param($hostIp, $port, $timeoutMs)
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($sw.ElapsedMilliseconds -lt $timeoutMs) {
            $c = New-Object System.Net.Sockets.TcpClient
            try {
                $t = $c.ConnectAsync($hostIp, [int]$port)
                if ($t.Wait(200) -and $t.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) { return $true }
            } catch {} finally { $c.Dispose() }
            Start-Sleep -Milliseconds 200
        }
        return $false
    }).AddArgument($script:OllamaHost).AddArgument($script:OllamaPort).AddArgument(15000)
    $script:StartAsync = $script:StartPs.BeginInvoke()
    $script:StartTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:StartTimer.Interval = [TimeSpan]::FromMilliseconds(300)
    $script:StartTimer.Add_Tick({
        if (-not $script:StartAsync.IsCompleted) { return }
        $script:StartTimer.Stop()
        $ok = $false
        try { $ok = $script:StartPs.EndInvoke($script:StartAsync)[0] } catch {}
        try { $script:StartPs.Dispose() } catch {}
        if ($ok) { Set-StatusUi "running" "Ollama is running"; if ($script:StartOllamaBtn) { $script:StartOllamaBtn.IsEnabled = $false } }
        else { Set-StatusUi "stopped" "Start failed"; if ($script:StartOllamaBtn) { $script:StartOllamaBtn.IsEnabled = $true } }
        $script:IsBusy = $false
    })
    $script:StartTimer.Start()
}

function Stop-Generation {
    if (-not $script:IsBusy) { return }
    if ($script:StreamTimer) { try { $script:StreamTimer.Stop() } catch {} }
    if ($script:SendPs) {
        try { $script:SendPs.Stop() } catch {}
        try { $script:SendPs.Dispose() } catch {}
        $script:SendPs = $null
    }
    $script:StreamQueue = $null; $script:StreamTimer = $null; $script:IsBusy = $false
    if ($script:SendButton) { $script:SendButton.IsEnabled = $true }
    if ($script:StopButton) { $script:StopButton.IsEnabled = $false; $script:StopButton.Visibility = "Collapsed" }
    Set-StatusUi "running" "Generation stopped by user."
    if ($null -ne $script:CurrentAssistantText) {
        $script:CurrentAssistantText += "`n[Stopped by user]"
        if ($script:ActiveAssistantBody) {
            try { Render-SegmentedMessage -BodyPanel $script:ActiveAssistantBody -Text $script:CurrentAssistantText -IsDark $script:IsDarkMode } catch {}
        }
        if ($script:ActiveAssistantEntry) {
            $script:ActiveAssistantEntry.content = $script:CurrentAssistantText
            $script:ActiveAssistantEntry.stopped = $true
            [void]$script:ChatHistory.Add($script:ActiveAssistantEntry)
            [void]$script:VisibleMessages.Add($script:ActiveAssistantEntry)
        } else {
            $stoppedEntry = @{ role = "assistant"; content = $script:CurrentAssistantText; stopped = $true }
            [void]$script:ChatHistory.Add($stoppedEntry)
            [void]$script:VisibleMessages.Add($stoppedEntry)
        }
    }
    if ($script:InputBox) { $script:InputBox.Focus() | Out-Null }
}

function Refresh-ModelsList {
    try {
        if (-not (Test-OllamaPort)) { return $false }
        $r = Invoke-RestMethod -Uri $script:OllamaTagsUrl -Method Get -TimeoutSec 3
        $script:AvailableModels.Clear()
        foreach ($m in $r.models) { [void]$script:AvailableModels.Add($m.name) }
        return $true
    } catch { return $false }
}

function Show-PullModelDialog {
    param([System.Windows.Window]$OwnerWindow = $script:Window)
    if ($script:IsBusy) { return }
    [xml]$pxaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Pull Model" Height="240" Width="480"
        WindowStartupLocation="CenterOwner" Background="#FAFAFA" FontFamily="Segoe UI">
    <Grid Margin="15">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <TextBlock Grid.Row="0" Text="Model name:" FontWeight="SemiBold" Margin="0,0,0,6"/>
        <TextBox Grid.Row="1" x:Name="PullNameInput" Height="30" Padding="6" FontSize="13" Background="White" BorderBrush="#E5E7EB"/>
        <TextBlock Grid.Row="2" x:Name="PullStatusText" Text="" FontFamily="Consolas" FontSize="11" Margin="0,8,0,0" TextWrapping="Wrap" Foreground="#6B7280"/>
        <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,8,0,0">
            <Button x:Name="PullGoBtn" Content="Pull" Width="90" Height="30" Margin="0,0,8,0" Background="#2563EB" Foreground="White" FontWeight="SemiBold" BorderThickness="0" Cursor="Hand"/>
            <Button x:Name="PullCancelBtn" Content="Close" Width="80" Height="30" Background="#E5E7EB" BorderThickness="0" Cursor="Hand"/>
        </StackPanel>
    </Grid>
</Window>
"@
    $pr = New-Object System.Xml.XmlNodeReader $pxaml
    $pullWin = [Windows.Markup.XamlReader]::Load($pr)
    if ($null -ne $OwnerWindow) { $pullWin.Owner = $OwnerWindow }
    Apply-DialogTheme -Win $pullWin
    $nameBox = $pullWin.FindName("PullNameInput"); $status = $pullWin.FindName("PullStatusText")
    $goBtn = $pullWin.FindName("PullGoBtn"); $cancelBtn = $pullWin.FindName("PullCancelBtn")
    $cancelBtn.Background = Get-Brush2 "BtnBg"; $cancelBtn.Foreground = Get-Brush2 "BtnText"
    $nameBox.Text = $script:ModelName
    $pullState = @{
        Win = $pullWin; NameBox = $nameBox; Status = $status; GoBtn = $goBtn
        PullQueue = $null; PullPs = $null; PullAsync = $null; PullTimer = $null
    }
    $pullWin.Tag = $pullState
    $cancelBtn.Tag = $pullState
    $goBtn.Tag = $pullState
    $cancelBtn.Add_Click({
        param($s, $e)
        if ($s.Tag -and $s.Tag.Win) { $s.Tag.Win.Close() }
    })
    $goBtn.Add_Click({
        param($s, $e)
        $st = $s.Tag
        if (-not $st -or [string]::IsNullOrWhiteSpace($st.NameBox.Text)) { return }
        $modelToPull = $st.NameBox.Text.Trim()
        $st.GoBtn.IsEnabled = $false; $st.NameBox.IsEnabled = $false; $st.Status.Text = "Starting..."
        $st.PullQueue = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
        $st.PullPs = [PowerShell]::Create()
        [void]$st.PullPs.AddScript({
            param($url, $model, $queue)
            try {
                Add-Type -AssemblyName System.Net.Http
                $body = @{ model = $model; stream = $true } | ConvertTo-Json
                $req = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Post, $url)
                $req.Content = [System.Net.Http.StringContent]::new($body, [System.Text.Encoding]::UTF8, "application/json")
                $client = [System.Net.Http.HttpClient]::new(); $client.Timeout = [TimeSpan]::FromHours(2)
                $resp = $client.SendAsync($req, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).Result
                if ($resp.IsSuccessStatusCode) {
                    $stream = $resp.Content.ReadAsStreamAsync().Result
                    $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8)
                    while (($line = $reader.ReadLine()) -ne $null) { if (-not [string]::IsNullOrWhiteSpace($line)) { $queue.Enqueue($line) } }
                    $reader.Dispose(); $stream.Dispose()
                } else { $queue.Enqueue("__ERR__HTTP $($resp.StatusCode)") }
                $client.Dispose()
            } catch { $queue.Enqueue("__ERR__$($_.Exception.Message)") }
            $queue.Enqueue("__DONE__")
        }).AddArgument("http://$($script:OllamaHost):$($script:OllamaPort)/api/pull").AddArgument($modelToPull).AddArgument($st.PullQueue)
        $st.PullAsync = $st.PullPs.BeginInvoke()
        $st.PullTimer = New-Object System.Windows.Threading.DispatcherTimer
        $st.PullTimer.Interval = [TimeSpan]::FromMilliseconds(200)
        $st.PullTimer.Tag = $st
        $st.PullTimer.Add_Tick({
            param($ts, $te)
            $st = $ts.Tag
            if (-not $st -or -not $st.PullQueue) { try { $ts.Stop() } catch {}; return }
            $chunk = $null
            while ($st.PullQueue.TryDequeue([ref]$chunk)) {
                if ($chunk -eq "__DONE__") {
                    $ts.Stop()
                    try { if ($st.PullPs) { $st.PullPs.EndInvoke($st.PullAsync) } } catch {}
                    try { if ($st.PullPs) { $st.PullPs.Dispose() } } catch {}
                    $st.PullPs = $null
                    $st.Status.Text = "Done. Refreshing models..."
                    Refresh-ModelsList | Out-Null
                    $st.GoBtn.IsEnabled = $true; $st.NameBox.IsEnabled = $true; return
                }
                if ($chunk -like "__ERR__*") { $st.Status.Text = "ERROR: $($chunk.Substring(7))"; continue }
                try {
                    $j = $chunk | ConvertFrom-Json
                    if ($j.status) {
                        $line = $j.status
                        if ($j.total -and $j.completed -and $j.total -gt 0) {
                            $pct = [math]::Round(($j.completed / $j.total) * 100, 1); $line += "  ($pct%)"
                        }
                        $st.Status.Text = $line
                    }
                } catch {}
            }
        })
        $st.PullTimer.Start()
    })
    $pullWin.Add_Closed({
        param($s, $e)
        $st = $s.Tag
        if ($st) {
            if ($st.PullTimer) { try { $st.PullTimer.Stop() } catch {} }
            if ($st.PullPs) { try { $st.PullPs.Stop() } catch {}; try { $st.PullPs.Dispose() } catch {} }
        }
    })
    Invoke-SafeShowDialog -WindowObject $pullWin
}

function Show-ManageModelsDialog {
    Refresh-ModelsList | Out-Null
    $items = if ($script:AvailableModels.Count -gt 0) { ($script:AvailableModels -join "`n") } else { "(none installed yet)" }
    [System.Windows.MessageBox]::Show("Installed models:`n`n$items`n`nCurrent model: $($script:ModelName)", "Models") | Out-Null
    Show-PullModelDialog -OwnerWindow $script:Window
}

# ==================== File Attach & Drag-Drop ====================
function Add-AttachmentFile {
    param([string]$FilePath)
    try {
        if (-not (Test-Path $FilePath -PathType Leaf)) { return }
        $sizeMB = [math]::Round((Get-Item $FilePath).Length / 1MB, 2)
        if ($sizeMB -gt $script:MaxFileSizeMB) {
            $ans = [System.Windows.MessageBox]::Show(
                "File '$([System.IO.Path]::GetFileName($FilePath))' is $sizeMB MB (limit $($script:MaxFileSizeMB) MB).`nContinue?",
                "Large file", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
            if ($ans -ne [System.Windows.MessageBoxResult]::Yes) { return }
        }
        [void]$script:AttachedFiles.Add($FilePath)
    } catch {}
}

function Update-AttachmentIndicator {
    if ($script:AttachedFiles.Count -eq 0) {
        $script:FileIndicatorText.Text = ""
        $script:FileIndicatorBorder.Visibility = [System.Windows.Visibility]::Collapsed; return
    }
    $names = ($script:AttachedFiles | ForEach-Object { [System.IO.Path]::GetFileName($_) }) -join ", "
    $script:FileIndicatorText.Text = "Attached $($script:AttachedFiles.Count) file(s): $names"
    $script:FileIndicatorBorder.Visibility = [System.Windows.Visibility]::Visible
}

function Attach-File {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Multiselect = $true
    $dlg.Filter = "All Supported|*.png;*.jpg;*.jpeg;*.bmp;*.gif;*.txt;*.log;*.md;*.ps1;*.py;*.json;*.csv;*.html;*.js|Images|*.png;*.jpg;*.jpeg;*.bmp;*.gif|Text & Code|*.txt;*.log;*.md;*.ps1;*.py;*.json;*.csv;*.html;*.js|All Files (*.*)|*.*"
    if ($dlg.ShowDialog()) {
        foreach ($f in $dlg.FileNames) { Add-AttachmentFile $f }
        Update-AttachmentIndicator
    }
}

function Clear-Attachment { $script:AttachedFiles.Clear(); Update-AttachmentIndicator }

# ==================== Save/Load & Context-Aware Clear ====================
function Save-ChatConversation {
    if ($script:ChatHistory.Count -eq 0) { [System.Windows.MessageBox]::Show("Nothing to save.", "Info") | Out-Null; return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = "Chat Session (*.json)|*.json|All Files (*.*)|*.*"
    $dlg.InitialDirectory = $script:ConvosDir
    $dlg.FileName = "Chat_$(Get-Date -Format 'yyyyMMdd_HHmmss').json"
    if ($dlg.ShowDialog()) {
        try {
            $data = [ordered]@{ Version=$script:AppVersion; SavedAt=(Get-Date -Format 'o'); Model=$script:ModelName; SystemPrompt=$script:SystemPrompt; Messages=$script:ChatHistory }
            ($data | ConvertTo-Json -Depth 12) | Out-File -FilePath $dlg.FileName -Encoding UTF8
            Show-OpenFileDialog -Message "Saved to:`n$($dlg.FileName)" -FilePath $dlg.FileName
        } catch { [System.Windows.MessageBox]::Show("Failed: $($_.Exception.Message)", "Error") | Out-Null }
    }
}

function Load-ChatConversation {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = "Chat Session (*.json)|*.json|All Files (*.*)|*.*"
    $dlg.InitialDirectory = $script:ConvosDir
    if (-not $dlg.ShowDialog()) { return }
    try {
        $raw = Read-FileSafely -FilePath $dlg.FileName
        $data = $raw | ConvertFrom-Json
        $script:ChatHistory.Clear()
        $script:VisibleMessages.Clear()
        foreach ($m in $data.Messages) {
            $entry = @{ role = $m.role; content = $m.content }
            if ($m.PSObject.Properties.Match('display').Count) { $entry.display = $m.display }
            if ($m.PSObject.Properties.Match('images').Count -and $m.images) { $entry.images = @($m.images) }
            if ($m.PSObject.Properties.Match('stopped').Count -and $m.stopped) { $entry.stopped = $true }
            [void]$script:ChatHistory.Add($entry)
            [void]$script:VisibleMessages.Add($entry)
        }
        Rebuild-ChatUI
    } catch { [System.Windows.MessageBox]::Show("Failed: $($_.Exception.Message)", "Error") | Out-Null }
}

function New-ChatConversation {
    $ans = [System.Windows.MessageBox]::Show("Clear current chat and AI memory?", "New Chat",
        [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Question)
    if ($ans -eq [System.Windows.MessageBoxResult]::Yes) {
        $script:ChatHistory.Clear()
        $script:VisibleMessages.Clear()
        $script:ChatPanel.Children.Clear()
        $script:AllBubbles.Clear()
        Clear-PreviewTabsSafely
        Clear-Attachment
        $script:StatsLabel.Text = ""
        Show-EmptyState
    }
}

function Clear-ChatAction {
    if ($script:IsBusy) { return }
    if (-not $script:ClearKeepsContext) {
        $script:ChatHistory.Clear()
    }
    $script:VisibleMessages.Clear()
    $script:ChatPanel.Children.Clear()
    $script:AllBubbles.Clear()
    Clear-PreviewTabsSafely
    Clear-Attachment
    $script:StatsLabel.Text = ""
    Show-EmptyState
    if ($script:ClearKeepsContext -and $script:ChatHistory.Count -gt 0) {
        Set-StatusUi "running" "Display cleared (AI context preserved: $($script:ChatHistory.Count) messages)"
    }
}

function Rebuild-ChatUI {
    $script:ChatPanel.Children.Clear()
    $script:AllBubbles.Clear()
    Clear-PreviewTabsSafely
    if ($script:VisibleMessages.Count -eq 0) { Show-EmptyState; return }
    foreach ($msg in $script:VisibleMessages) {
        if ($msg.role -eq "user") {
            $display = if ($msg.display) { $msg.display } else { $msg.content }
            [void](New-MessageBubble -Sender "You" -Text $display -LightColor "#EFF6FF" -DarkColor "#172A45" -Entry $msg -Role "user")
        } elseif ($msg.role -eq "assistant") {
            [void](New-MessageBubble -Sender "Assistant" -Text $msg.content -LightColor "#F9FAFB" -DarkColor "#181B21" -Entry $msg -Role "assistant")
        }
    }
    if ($null -ne $script:ChatScroll) { try { $script:ChatScroll.ScrollToEnd() } catch {} }
}

function Export-Chat {
    if ($script:ChatHistory.Count -eq 0) { [System.Windows.MessageBox]::Show("No conversation.", "Info") | Out-Null; return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = "Text Files (*.txt)|*.txt"
    $dlg.FileName = "SnwOllamaChat_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    if ($dlg.ShowDialog()) {
        $lines = foreach ($m in $script:ChatHistory) {
            $who = if ($m.role -eq "user") { "You" } elseif ($m.role -eq "assistant") { "Assistant" } else { $m.role }
            "[$who]`r`n$($m.content)`r`n"
        }
        [System.IO.File]::WriteAllText($dlg.FileName, ($lines -join "`r`n"), [System.Text.UTF8Encoding]::new($false))
        Show-OpenFileDialog -Message "Exported to:`n$($dlg.FileName)" -FilePath $dlg.FileName
    }
}

# ==================== Settings Window (with Font Family & Size + Theme Support) ====================
function Show-SettingsWindow {
    if ($script:SettingsWindow -and $script:SettingsWindow.IsVisible) { $script:SettingsWindow.Activate(); return }
    [xml]$sxaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Ollama Configuration" Height="720" Width="600"
        WindowStartupLocation="CenterOwner" Background="#FAFAFA" FlowDirection="LeftToRight" FontFamily="Segoe UI">
    <Grid Margin="12">
        <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <TabControl Grid.Row="0" Background="White" BorderBrush="#E5E7EB">
            <TabItem Header="General">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <Grid Margin="15">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <StackPanel Grid.Row="0" Orientation="Horizontal" Margin="0,0,0,15">
                            <StackPanel Margin="0,0,10,0">
                                <TextBlock Text="Host IP:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                <TextBox x:Name="HostInput" Width="180" Height="28" Padding="4" FontSize="13" BorderBrush="#E5E7EB"/>
                            </StackPanel>
                            <StackPanel>
                                <TextBlock Text="Port:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                                <TextBox x:Name="PortInput" Width="100" Height="28" Padding="4" FontSize="13" BorderBrush="#E5E7EB"/>
                            </StackPanel>
                        </StackPanel>
                        <StackPanel Grid.Row="1" Margin="0,0,0,15">
                            <TextBlock Text="Model Name:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <StackPanel Orientation="Horizontal">
                                <ComboBox x:Name="ModelComboInput" Width="340" Height="28" IsEditable="True" FontSize="13"/>
                                <Button x:Name="RefreshModelsBtn" Content="Refresh" Width="64" Height="28" Margin="6,0,0,0"/>
                                <Button x:Name="PullModelBtn" Content="Pull" Width="64" Height="28" Margin="6,0,0,0"/>
                            </StackPanel>
                        </StackPanel>
                        <StackPanel Grid.Row="2" Margin="0,0,0,15">
                            <TextBlock Text="System Prompt:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <TextBox x:Name="PromptInput" Height="90" Padding="6" FontSize="12" TextWrapping="Wrap" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" BorderBrush="#E5E7EB"/>
                        </StackPanel>
                        <StackPanel Grid.Row="3" Margin="0,0,0,15">
                            <TextBlock Text="In-Chat Table Display Mode:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="TableModeCombo" Height="28" FontSize="13">
                                <ComboBoxItem Content="FlowDocument Table (Clean)" Tag="FlowTable"/>
                                <ComboBoxItem Content="DataGrid (Sortable)" Tag="DataGrid"/>
                            </ComboBox>
                        </StackPanel>
                        <CheckBox x:Name="KeepContextCheckbox" Grid.Row="4" Content="Keep AI memory (context) when clicking 'Clear'" Margin="0,5,0,5" FontWeight="SemiBold"/>
                        <CheckBox x:Name="ShowCodeCheckbox" Grid.Row="5" Content="Show Preview pane" Margin="0,5,0,5" FontWeight="SemiBold"/>
                        <CheckBox x:Name="SendWithCtrlEnterCheckbox" Grid.Row="6" Content="Send with Ctrl+Enter" Margin="0,5,0,5" FontWeight="SemiBold"/>
                        <TextBlock Grid.Row="7" Text="Settings saved to %APPDATA%\SnwOllamaChat\settings.json" FontSize="11" Foreground="Gray" Margin="0,10,0,0" TextWrapping="Wrap"/>
                    </Grid>
                </ScrollViewer>
            </TabItem>
            <TabItem Header="Typography">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <Grid Margin="15">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <StackPanel Grid.Row="0" Margin="0,0,0,15">
                            <TextBlock Text="UI &amp; Chat Font Family:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="UiFontCombo" Height="28" IsEditable="True" FontSize="13">
                                <ComboBoxItem Content="Segoe UI" Tag="Segoe UI"/>
                                <ComboBoxItem Content="Tahoma" Tag="Tahoma"/>
                                <ComboBoxItem Content="Cairo" Tag="Cairo"/>
                                <ComboBoxItem Content="Tajawal" Tag="Tajawal"/>
                                <ComboBoxItem Content="IBM Plex Sans Arabic" Tag="IBM Plex Sans Arabic"/>
                                <ComboBoxItem Content="Arial" Tag="Arial"/>
                            </ComboBox>
                        </StackPanel>
                        <StackPanel Grid.Row="1" Margin="0,0,0,15">
                            <TextBlock Text="Chat Font Size (px):" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="ChatFontSizeCombo" Height="28" FontSize="13">
                                <ComboBoxItem Content="13" Tag="13"/><ComboBoxItem Content="14" Tag="14"/>
                                <ComboBoxItem Content="15" Tag="15"/><ComboBoxItem Content="16" Tag="16"/>
                                <ComboBoxItem Content="18" Tag="18"/><ComboBoxItem Content="20" Tag="20"/>
                            </ComboBox>
                        </StackPanel>
                        <StackPanel Grid.Row="2" Margin="0,0,0,15">
                            <TextBlock Text="Code Font Family:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="CodeFontCombo" Height="28" IsEditable="True" FontSize="13">
                                <ComboBoxItem Content="Consolas" Tag="Consolas"/>
                                <ComboBoxItem Content="Cascadia Mono" Tag="Cascadia Mono"/>
                                <ComboBoxItem Content="Courier New" Tag="Courier New"/>
                            </ComboBox>
                        </StackPanel>
                        <StackPanel Grid.Row="3" Margin="0,0,0,15">
                            <TextBlock Text="Code Font Size (px):" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="CodeFontSizeCombo" Height="28" FontSize="13">
                                <ComboBoxItem Content="11" Tag="11"/><ComboBoxItem Content="12" Tag="12"/>
                                <ComboBoxItem Content="13" Tag="13"/><ComboBoxItem Content="14" Tag="14"/>
                                <ComboBoxItem Content="15" Tag="15"/><ComboBoxItem Content="16" Tag="16"/>
                            </ComboBox>
                        </StackPanel>
                    </Grid>
                </ScrollViewer>
            </TabItem>
            <TabItem Header="Model Speed">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <Grid Margin="15">
                        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                        <StackPanel Grid.Row="0" Margin="0,0,0,15">
                            <TextBlock Text="Speed Preset:" FontWeight="Bold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="SpeedPresetInput" Height="28" FontSize="13">
                                <ComboBoxItem Content="Max Speed" Tag="Max"/>
                                <ComboBoxItem Content="Balanced" Tag="Balanced"/>
                                <ComboBoxItem Content="Quality" Tag="Quality"/>
                                <ComboBoxItem Content="Custom" Tag="Custom"/>
                            </ComboBox>
                        </StackPanel>
                        <StackPanel Grid.Row="1" Margin="0,0,0,15">
                            <TextBlock Text="Keep Alive:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="KeepAliveInput" Height="28" FontSize="13">
                                <ComboBoxItem Content="-1 (Forever)" Tag="-1"/>
                                <ComboBoxItem Content="1h" Tag="1h"/>
                                <ComboBoxItem Content="5m" Tag="5m"/>
                                <ComboBoxItem Content="0 (Unload)" Tag="0"/>
                            </ComboBox>
                        </StackPanel>
                        <StackPanel Grid.Row="2" Margin="0,0,0,15">
                            <TextBlock Text="Context Window (num_ctx):" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="NumCtxInput" Height="28" FontSize="13">
                                <ComboBoxItem Content="1024" Tag="1024"/><ComboBoxItem Content="2048" Tag="2048"/>
                                <ComboBoxItem Content="4096" Tag="4096"/><ComboBoxItem Content="8192" Tag="8192"/>
                            </ComboBox>
                        </StackPanel>
                        <StackPanel Grid.Row="3" Margin="0,0,0,15">
                            <TextBlock Text="CPU Threads:" FontWeight="SemiBold" Margin="0,0,0,4"/>
                            <ComboBox x:Name="NumThreadInput" Height="28" FontSize="13">
                                <ComboBoxItem Content="0 (Auto)" Tag="0"/><ComboBoxItem Content="4" Tag="4"/>
                                <ComboBoxItem Content="6" Tag="6"/><ComboBoxItem Content="8" Tag="8"/>
                                <ComboBoxItem Content="12" Tag="12"/><ComboBoxItem Content="16" Tag="16"/>
                            </ComboBox>
                        </StackPanel>
                    </Grid>
                </ScrollViewer>
            </TabItem>
            <TabItem Header="Sampling">
                <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <Grid Margin="15">
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>
                        <StackPanel Grid.Row="0" Margin="0,0,0,12"><TextBlock Text="Temperature:" FontWeight="SemiBold" Margin="0,0,0,4"/><TextBox x:Name="TempInput" Width="120" Height="28" Padding="4" FontSize="13" HorizontalAlignment="Left" BorderBrush="#E5E7EB"/></StackPanel>
                        <StackPanel Grid.Row="1" Margin="0,0,0,12"><TextBlock Text="Top P:" FontWeight="SemiBold" Margin="0,0,0,4"/><TextBox x:Name="TopPInput" Width="120" Height="28" Padding="4" FontSize="13" HorizontalAlignment="Left" BorderBrush="#E5E7EB"/></StackPanel>
                        <StackPanel Grid.Row="2" Margin="0,0,0,12"><TextBlock Text="Top K:" FontWeight="SemiBold" Margin="0,0,0,4"/><TextBox x:Name="TopKInput" Width="120" Height="28" Padding="4" FontSize="13" HorizontalAlignment="Left" BorderBrush="#E5E7EB"/></StackPanel>
                        <StackPanel Grid.Row="3" Margin="0,0,0,12"><TextBlock Text="Repeat Penalty:" FontWeight="SemiBold" Margin="0,0,0,4"/><TextBox x:Name="RepPenInput" Width="120" Height="28" Padding="4" FontSize="13" HorizontalAlignment="Left" BorderBrush="#E5E7EB"/></StackPanel>
                        <StackPanel Grid.Row="4" Margin="0,0,0,12"><TextBlock Text="Seed (-1 = random):" FontWeight="SemiBold" Margin="0,0,0,4"/><TextBox x:Name="SeedInput" Width="120" Height="28" Padding="4" FontSize="13" HorizontalAlignment="Left" BorderBrush="#E5E7EB"/></StackPanel>
                        <Button Grid.Row="5" x:Name="ResetSamplingBtn" Content="Reset Defaults" Width="130" Height="28" HorizontalAlignment="Left" Margin="0,10,0,0"/>
                    </Grid>
                </ScrollViewer>
            </TabItem>
        </TabControl>
        <StackPanel Grid.Row="1" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
            <Button x:Name="ResetSettingsBtn" Content="Reset to Defaults" Width="140" Height="32" Margin="0,0,8,0" Background="#DC2626" Foreground="White" FontWeight="SemiBold" BorderThickness="0" Cursor="Hand"/>
            <Button x:Name="SaveSettingsBtn" Content="Save &amp; Apply" Width="120" Height="32" Margin="0,0,8,0" Background="#2563EB" Foreground="White" FontWeight="SemiBold" BorderThickness="0" Cursor="Hand"/>
            <Button x:Name="CloseSettingsBtn" Content="Cancel" Width="80" Height="32" Background="#E5E7EB" BorderThickness="0" Cursor="Hand"/>
        </StackPanel>
    </Grid>
</Window>
"@
    $sreader = New-Object System.Xml.XmlNodeReader $sxaml
    $script:SettingsWindow = [Windows.Markup.XamlReader]::Load($sreader)
    $script:SettingsWindow.Owner = $script:Window
    Apply-DialogTheme -Win $script:SettingsWindow

    $ui = @{
        Win                = $script:SettingsWindow
        HostBox            = $script:SettingsWindow.FindName("HostInput")
        PortBox            = $script:SettingsWindow.FindName("PortInput")
        ModelCombo         = $script:SettingsWindow.FindName("ModelComboInput")
        RefreshModelsBtn   = $script:SettingsWindow.FindName("RefreshModelsBtn")
        PullModelBtn       = $script:SettingsWindow.FindName("PullModelBtn")
        PromptBox          = $script:SettingsWindow.FindName("PromptInput")
        TableModeCombo     = $script:SettingsWindow.FindName("TableModeCombo")
        KeepContextCheck   = $script:SettingsWindow.FindName("KeepContextCheckbox")
        ShowCodeCheck      = $script:SettingsWindow.FindName("ShowCodeCheckbox")
        SendCtrlEnterCheck = $script:SettingsWindow.FindName("SendWithCtrlEnterCheckbox")
        UiFontCombo        = $script:SettingsWindow.FindName("UiFontCombo")
        ChatFontSizeCombo  = $script:SettingsWindow.FindName("ChatFontSizeCombo")
        CodeFontCombo      = $script:SettingsWindow.FindName("CodeFontCombo")
        CodeFontSizeCombo  = $script:SettingsWindow.FindName("CodeFontSizeCombo")
        PresetBox          = $script:SettingsWindow.FindName("SpeedPresetInput")
        KeepAliveBox       = $script:SettingsWindow.FindName("KeepAliveInput")
        NumCtxBox          = $script:SettingsWindow.FindName("NumCtxInput")
        NumThreadBox       = $script:SettingsWindow.FindName("NumThreadInput")
        TempBox            = $script:SettingsWindow.FindName("TempInput")
        TopPBox            = $script:SettingsWindow.FindName("TopPInput")
        TopKBox            = $script:SettingsWindow.FindName("TopKInput")
        RepPenBox          = $script:SettingsWindow.FindName("RepPenInput")
        SeedBox            = $script:SettingsWindow.FindName("SeedInput")
        ResetSamplingBtn   = $script:SettingsWindow.FindName("ResetSamplingBtn")
        ResetSettingsBtn   = $script:SettingsWindow.FindName("ResetSettingsBtn")
        SaveBtn            = $script:SettingsWindow.FindName("SaveSettingsBtn")
        CloseBtn           = $script:SettingsWindow.FindName("CloseSettingsBtn")
    }
    $ui.CloseBtn.Background = Get-Brush2 "BtnBg"; $ui.CloseBtn.Foreground = Get-Brush2 "BtnText"

    $ui.HostBox.Text = $script:OllamaHost; $ui.PortBox.Text = $script:OllamaPort
    $ui.PromptBox.Text = $script:SystemPrompt
    $ui.KeepContextCheck.IsChecked = $script:ClearKeepsContext
    $ui.ShowCodeCheck.IsChecked = $script:ShowCodePreview
    $ui.SendCtrlEnterCheck.IsChecked = $script:SendWithCtrlEnter
    $ui.UiFontCombo.Text = $script:UiFontFamily
    $ui.CodeFontCombo.Text = $script:CodeFontFamily
    $ui.TempBox.Text = $script:Temperature; $ui.TopPBox.Text = $script:TopP
    $ui.TopKBox.Text = $script:TopK; $ui.RepPenBox.Text = $script:RepeatPenalty
    $ui.SeedBox.Text = $script:Seed

    Refresh-ModelsList | Out-Null
    foreach ($m in $script:AvailableModels) { [void]$ui.ModelCombo.Items.Add($m) }
    $ui.ModelCombo.Text = $script:ModelName

    function script:Select-ComboTag($combo, $tag) {
        foreach ($item in $combo.Items) { if ($item.Tag -eq "$tag") { $combo.SelectedItem = $item; break } }
    }
    Select-ComboTag $ui.TableModeCombo $script:TableRenderMode
    Select-ComboTag $ui.ChatFontSizeCombo "$($script:ChatFontSize)"
    Select-ComboTag $ui.CodeFontSizeCombo "$($script:CodeFontSize)"
    Select-ComboTag $ui.PresetBox $script:SpeedPreset
    Select-ComboTag $ui.KeepAliveBox $script:KeepAlive
    Select-ComboTag $ui.NumCtxBox $script:NumCtx
    Select-ComboTag $ui.NumThreadBox $script:NumThread

    function script:Update-ManualInputsState($u) {
        $custom = ($u.PresetBox.SelectedItem -and $u.PresetBox.SelectedItem.Tag -eq "Custom")
        $u.KeepAliveBox.IsEnabled = $custom; $u.NumCtxBox.IsEnabled = $custom; $u.NumThreadBox.IsEnabled = $custom
    }
    Update-ManualInputsState $ui

    foreach ($ctrl in @($ui.PresetBox, $ui.RefreshModelsBtn, $ui.PullModelBtn, $ui.ResetSamplingBtn, $ui.SaveBtn)) {
        $ctrl.Tag = $ui
    }

    $ui.PresetBox.Add_SelectionChanged({
        param($s, $e)
        $u = $s.Tag; if (-not $u -or -not $u.PresetBox.SelectedItem) { return }
        $tag = $u.PresetBox.SelectedItem.Tag
        if ($tag -eq "Max") { Select-ComboTag $u.KeepAliveBox "-1"; Select-ComboTag $u.NumCtxBox "1024"; Select-ComboTag $u.NumThreadBox "0" }
        elseif ($tag -eq "Balanced") { Select-ComboTag $u.KeepAliveBox "-1"; Select-ComboTag $u.NumCtxBox "2048"; Select-ComboTag $u.NumThreadBox "0" }
        elseif ($tag -eq "Quality") { Select-ComboTag $u.KeepAliveBox "5m"; Select-ComboTag $u.NumCtxBox "4096"; Select-ComboTag $u.NumThreadBox "0" }
        Update-ManualInputsState $u
    })

    $ui.RefreshModelsBtn.Add_Click({
        param($s, $e)
        $u = $s.Tag; if (-not $u) { return }
        $null = Refresh-ModelsList
        $u.ModelCombo.Items.Clear()
        foreach ($m in $script:AvailableModels) { [void]$u.ModelCombo.Items.Add($m) }
        $u.ModelCombo.Text = $script:ModelName
    })
    $ui.PullModelBtn.Add_Click({
        param($s, $e)
        $u = $s.Tag; if (-not $u) { return }
        Show-PullModelDialog -OwnerWindow $script:SettingsWindow
        $u.ModelCombo.Items.Clear()
        foreach ($m in $script:AvailableModels) { [void]$u.ModelCombo.Items.Add($m) }
        if ($script:AvailableModels.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($script:ModelName)) { $u.ModelCombo.Text = $script:ModelName }
    })
    $ui.ResetSamplingBtn.Add_Click({
        param($s, $e)
        $u = $s.Tag; if (-not $u) { return }
        $u.TempBox.Text = "0.7"; $u.TopPBox.Text = "0.9"; $u.TopKBox.Text = "40"; $u.RepPenBox.Text = "1.1"; $u.SeedBox.Text = "-1"
    })
    $ui.ResetSettingsBtn.Add_Click({ Reset-AllSettings })

    $ui.SaveBtn.Add_Click({
        param($s, $e)
        $u = $s.Tag; if (-not $u) { return }
        $script:OllamaHost = $u.HostBox.Text.Trim()
        $script:OllamaPort = $u.PortBox.Text.Trim()
        $script:OllamaChatUrl = "http://$($script:OllamaHost):$($script:OllamaPort)/api/chat"
        $script:OllamaTagsUrl = "http://$($script:OllamaHost):$($script:OllamaPort)/api/tags"
        $script:ModelName = $u.ModelCombo.Text.Trim()
        $script:SystemPrompt = $u.PromptBox.Text.Trim()
        $script:TableRenderMode = if ($u.TableModeCombo.SelectedItem) { $u.TableModeCombo.SelectedItem.Tag } else { "FlowTable" }
        $script:ClearKeepsContext = [bool]$u.KeepContextCheck.IsChecked
        $script:SendWithCtrlEnter = [bool]$u.SendCtrlEnterCheck.IsChecked
        if (-not [string]::IsNullOrWhiteSpace($u.UiFontCombo.Text)) { $script:UiFontFamily = $u.UiFontCombo.Text.Trim() }
        if (-not [string]::IsNullOrWhiteSpace($u.CodeFontCombo.Text)) { $script:CodeFontFamily = $u.CodeFontCombo.Text.Trim() }
        if ($u.ChatFontSizeCombo.SelectedItem) { $script:ChatFontSize = [int]$u.ChatFontSizeCombo.SelectedItem.Tag }
        if ($u.CodeFontSizeCombo.SelectedItem) { $script:CodeFontSize = [int]$u.CodeFontSizeCombo.SelectedItem.Tag }
        if ($u.PresetBox.SelectedItem) { $script:SpeedPreset = $u.PresetBox.SelectedItem.Tag }
        if ($u.KeepAliveBox.SelectedItem) { $script:KeepAlive = $u.KeepAliveBox.SelectedItem.Tag }
        if ($u.NumCtxBox.SelectedItem) { $script:NumCtx = $u.NumCtxBox.SelectedItem.Tag }
        if ($u.NumThreadBox.SelectedItem) { $script:NumThread = $u.NumThreadBox.SelectedItem.Tag }
        $script:Temperature = $u.TempBox.Text.Trim()
        $script:TopP = $u.TopPBox.Text.Trim()
        $script:TopK = $u.TopKBox.Text.Trim()
        $script:RepeatPenalty = $u.RepPenBox.Text.Trim()
        $script:Seed = $u.SeedBox.Text.Trim()
        $script:ShowCodePreview = [bool]$u.ShowCodeCheck.IsChecked
        Apply-CodePreviewVisibility
        Apply-Typography
        $script:HeaderModelLabel.Text = $script:ModelName
        Update-InputHint
        Update-OllamaStatus | Out-Null
        Save-AppSettings
        if ($script:VisibleMessages.Count -gt 0) { Rebuild-ChatUI } else { Show-EmptyState }
        if (-not [string]::IsNullOrWhiteSpace($script:CurrentAssistantText)) { Extract-CodePreview -Text $script:CurrentAssistantText }
        $script:SettingsWindow.Close()
    })
    $ui.CloseBtn.Add_Click({ if ($script:SettingsWindow) { $script:SettingsWindow.Close() } })
    Invoke-SafeShowDialog -WindowObject $script:SettingsWindow
}

# ==================== Payload Builder ====================
function Build-OptionsHash {
    $h = @{}; $v = 0; $d = 0.0
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $numStyle = [System.Globalization.NumberStyles]::Float
    if ([int]::TryParse("$($script:NumCtx)", [ref]$v) -and $v -gt 0) { $h["num_ctx"] = $v }
    if ([int]::TryParse("$($script:NumThread)", [ref]$v) -and $v -gt 0) { $h["num_thread"] = $v }
    if ([double]::TryParse("$($script:Temperature)", $numStyle, $inv, [ref]$d)) { $h["temperature"] = $d }
    if ([double]::TryParse("$($script:TopP)", $numStyle, $inv, [ref]$d) -and $d -ge 0 -and $d -le 1) { $h["top_p"] = $d }
    if ([int]::TryParse("$($script:TopK)", [ref]$v) -and $v -ge 0) { $h["top_k"] = $v }
    if ([double]::TryParse("$($script:RepeatPenalty)", $numStyle, $inv, [ref]$d) -and $d -gt 0) { $h["repeat_penalty"] = $d }
    if ([int]::TryParse("$($script:Seed)", [ref]$v) -and $v -ne -1) { $h["seed"] = $v }
    return $h
}

# ==================== Send Chat Message ====================
function Send-ChatMessage {
    param([hashtable]$UserEntry, [string]$DisplayText)
    if ($script:IsBusy -or -not $UserEntry) { return }

    if ($script:AvailableModels.Count -gt 0 -and -not ($script:AvailableModels -contains $script:ModelName)) {
        $ans = [System.Windows.MessageBox]::Show(
            "Model '$($script:ModelName)' not found in installed list.`nContinue anyway?",
            "Model not found", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
        if ($ans -ne [System.Windows.MessageBoxResult]::Yes) { return }
    }

    try {
        $script:IsBusy = $true
        $script:UserIsScrollingUp = $false
        if ($script:VisibleMessages.Count -eq 0) { $script:ChatPanel.Children.Clear() }
        [void]$script:ChatHistory.Add($UserEntry)
        [void]$script:VisibleMessages.Add($UserEntry)
        [void](New-MessageBubble -Sender "You" -Text $DisplayText -LightColor "#EFF6FF" -DarkColor "#172A45" -Entry $UserEntry -Role "user")

        $script:SendButton.IsEnabled = $false
        $script:StopButton.IsEnabled = $true
        $script:StopButton.Visibility = "Visible"
        $script:StatusLabel.Text = "Assistant is streaming..."

        $assistantEntry = @{ role = "assistant"; content = "" }
        $script:ActiveAssistantEntry = $assistantEntry

        $typing = $null
        try { $typing = Show-TypingIndicator } catch {}

        $bubbleRefs = New-MessageBubble -Sender "Assistant" -Text "" -LightColor "#FFFFFF" -DarkColor "#181B21" -Entry $assistantEntry -Role "assistant"
        if ($typing) {
            try { $typing.Timer.Stop() } catch {}
            try { [void]$script:ChatPanel.Children.Remove($typing.Border) } catch {}
        }

        $script:ActiveAssistantBody = $bubbleRefs.BodyPanel
        $script:ActiveAssistantRich = $bubbleRefs.RichTextBox

        foreach ($b in $script:AllBubbles) {
            if ($b -is [System.Windows.Controls.Border]) {
                $b.BorderBrush = Get-Brush2 "AiBorder"; $b.BorderThickness = 1
            }
        }
        if ($bubbleRefs.Border) {
            $bubbleRefs.Border.BorderBrush = Get-Brush2 "Accent"
            $bubbleRefs.Border.BorderThickness = 2
        }

        $script:CurrentAssistantText = ""
        Clear-PreviewTabsSafely
        $script:StatsLabel.Text = ""

        $messages = New-Object System.Collections.ArrayList
        [void]$messages.Add(@{ role = "system"; content = $script:SystemPrompt })
        foreach ($m in $script:ChatHistory) {
            $entry = @{ role = $m.role; content = $m.content }
            if ($m.images) { $entry["images"] = @($m.images) }
            [void]$messages.Add($entry)
        }

        $optionsHash = Build-OptionsHash
        $kaRaw = "$($script:KeepAlive)".Trim()
        $kaInt = 0
        $kaValue = if ([int]::TryParse($kaRaw, [ref]$kaInt)) { $kaInt } elseif ([string]::IsNullOrWhiteSpace($kaRaw)) { "5m" } else { $kaRaw }
        $payloadHash = @{
            model = $script:ModelName
            messages = $messages
            stream = $true
            keep_alive = $kaValue
        }
        if ($optionsHash.Count -gt 0) { $payloadHash["options"] = $optionsHash }
        $payload = $payloadHash | ConvertTo-Json -Depth 10 -Compress

        $script:StreamQueue = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
        $script:SendPs = [PowerShell]::Create()
        [void]$script:SendPs.AddScript({
            param($url, $body, $queue)
            try {
                Add-Type -AssemblyName System.Net.Http
                $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Post, $url)
                $request.Content = [System.Net.Http.StringContent]::new($body, [System.Text.Encoding]::UTF8, "application/json")
                $client = [System.Net.Http.HttpClient]::new()
                $client.Timeout = [TimeSpan]::FromMinutes(10)
                $response = $client.SendAsync($request, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).Result
                if ($response.IsSuccessStatusCode) {
                    $stream = $response.Content.ReadAsStreamAsync().Result
                    $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8)
                    while (($line = $reader.ReadLine()) -ne $null) {
                        if ([string]::IsNullOrWhiteSpace($line)) { continue }
                        try {
                            $json = $line | ConvertFrom-Json
                            if ($json.error) {
                                $queue.Enqueue("`r`n[Ollama Error: $($json.error)]")
                                break
                            }
                            if ($json.done) {
                                $stats = @{
                                    prompt_eval_count = $json.prompt_eval_count
                                    eval_count        = $json.eval_count
                                    eval_duration     = $json.eval_duration
                                    total_duration    = $json.total_duration
                                } | ConvertTo-Json -Compress
                                $queue.Enqueue("__STATS__:$stats")
                                break
                            }
                            $chunkText = $null
                            if ($json.message -and $json.message.content) { $chunkText = $json.message.content }
                            elseif ($json.response) { $chunkText = $json.response }
                            if (-not [string]::IsNullOrEmpty($chunkText)) { $queue.Enqueue($chunkText) }
                        } catch {}
                    }
                    $reader.Dispose(); $stream.Dispose()
                } else {
                    $errDetail = ""
                    try { $errDetail = $response.Content.ReadAsStringAsync().Result } catch {}
                    $queue.Enqueue("`r`n[Error: HTTP $($response.StatusCode) $errDetail]")
                }
                $client.Dispose()
            } catch {
                $queue.Enqueue("`r`n[Error: $($_.Exception.Message)]")
            }
            $queue.Enqueue("__DONE__")
        }).AddArgument($script:OllamaChatUrl).AddArgument($payload).AddArgument($script:StreamQueue)

        $script:SendAsync = $script:SendPs.BeginInvoke()
        $script:StreamTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:StreamTimer.Interval = [TimeSpan]::FromMilliseconds(40)

        $script:StreamTimer.Add_Tick({
            if ($null -eq $script:StreamTimer -or $null -eq $script:StreamQueue) {
                try { if ($script:StreamTimer) { $script:StreamTimer.Stop() } } catch {}
                return
            }
            try {
                $chunk = $null; $pendingBuffer = ""; $isDone = $false
                while ($script:StreamQueue -and $script:StreamQueue.TryDequeue([ref]$chunk)) {
                    if ($chunk -like "__STATS__:*") {
                        try {
                            $j = $chunk.Substring(9) | ConvertFrom-Json
                            $inTok  = if ($j.prompt_eval_count) { [int]$j.prompt_eval_count } else { 0 }
                            $outTok = if ($j.eval_count)        { [int]$j.eval_count }        else { 0 }
                            $durNs  = if ($j.eval_duration)     { [double]$j.eval_duration }   else { 0 }
                            $tps = if ($durNs -gt 0) { [math]::Round($outTok / ($durNs / 1e9), 1) } else { 0 }
                            $ctx = 0; [void][int]::TryParse($script:NumCtx, [ref]$ctx)
                            $usage = if ($ctx -gt 0) { [math]::Round(($inTok + $outTok) / $ctx * 100, 1) } else { 0 }
                            if ($null -ne $script:StatsLabel) {
                                $script:StatsLabel.Text = "In: $inTok | Out: $outTok | $tps tok/s | Ctx: $usage%"
                            }
                        } catch {}
                        continue
                    }
                    if ($chunk -eq "__DONE__") { $isDone = $true; break }
                    $pendingBuffer += $chunk
                }
                if ($pendingBuffer.Length -gt 0) {
                    $script:CurrentAssistantText += $pendingBuffer
                    if ($null -ne $script:ActiveAssistantRich) {
                        try { $script:ActiveAssistantRich.AppendText($pendingBuffer) } catch {}
                    }
                    if ($null -ne $script:ChatScroll -and -not $script:UserIsScrollingUp) {
                        try { $script:ChatScroll.ScrollToEnd() } catch {}
                    }
                }
                if ($isDone) {
                    try { $script:StreamTimer.Stop() } catch {}
                    try { if ($script:SendPs) { $script:SendPs.EndInvoke($script:SendAsync) } } catch {}
                    try { if ($script:SendPs) { $script:SendPs.Dispose() } } catch {}
                    $script:SendPs = $null
                    try {
                        if ($null -ne $script:ActiveAssistantBody) {
                            Render-SegmentedMessage -BodyPanel $script:ActiveAssistantBody -Text $script:CurrentAssistantText -IsDark $script:IsDarkMode
                        }
                        if ($script:ShowCodePreview -and $null -ne $script:CodePreviewTabs) {
                            Extract-CodePreview -Text $script:CurrentAssistantText
                        }
                        if ($null -ne $script:ActiveAssistantEntry) {
                            $script:ActiveAssistantEntry.content = $script:CurrentAssistantText
                            [void]$script:ChatHistory.Add($script:ActiveAssistantEntry)
                            [void]$script:VisibleMessages.Add($script:ActiveAssistantEntry)
                        } else {
                            $entry = @{ role = "assistant"; content = $script:CurrentAssistantText }
                            [void]$script:ChatHistory.Add($entry)
                            [void]$script:VisibleMessages.Add($entry)
                        }
                    } catch { Write-SessionLog "Post-stream render error: $($_.Exception.Message)" "ERROR" }

                    $script:IsBusy = $false
                    if ($null -ne $script:SendButton) { $script:SendButton.IsEnabled = $true }
                    if ($null -ne $script:StopButton) { $script:StopButton.IsEnabled = $false; $script:StopButton.Visibility = "Collapsed" }
                    try { Set-StatusUi "running" "Ollama is running at $($script:OllamaHost):$($script:OllamaPort)" } catch {}
                    if ($null -ne $script:ChatScroll -and -not $script:UserIsScrollingUp) { try { $script:ChatScroll.ScrollToEnd() } catch {} }
                    if ($null -ne $script:InputBox) { try { $script:InputBox.Focus() | Out-Null } catch {} }
                }
            } catch {
                try { if ($script:StreamTimer) { $script:StreamTimer.Stop() } } catch {}
                Write-SessionLog "StreamTimer error: $($_.Exception.Message)" "ERROR"
                try { if ($script:SendPs) { $script:SendPs.Stop() } } catch {}
                try { if ($script:SendPs) { $script:SendPs.Dispose() } } catch {}
                $script:SendPs = $null; $script:StreamQueue = $null; $script:StreamTimer = $null; $script:IsBusy = $false
                if ($null -ne $script:SendButton) { $script:SendButton.IsEnabled = $true }
                if ($null -ne $script:StopButton) { $script:StopButton.IsEnabled = $false; $script:StopButton.Visibility = "Collapsed" }
                if ($null -ne $script:StatusLabel) { $script:StatusLabel.Text = "Error recovered. You can send again." }
            }
        })
        $script:StreamTimer.Start()
    } catch {
        Write-SessionLog "Send-ChatMessage error: $($_.Exception.Message)" "ERROR"
        $script:IsBusy = $false
        if ($null -ne $script:SendButton) { $script:SendButton.IsEnabled = $true }
        if ($null -ne $script:StopButton) { $script:StopButton.IsEnabled = $false; $script:StopButton.Visibility = "Collapsed" }
        try { Set-StatusUi "running" "Ollama is running (error recovered)" } catch {}
    }
}

function Send-Message {
    try {
        if ($script:IsBusy) { return }
        $userText = $script:InputBox.Text.Trim()
        $hasFiles = $script:AttachedFiles.Count -gt 0
        if ([string]::IsNullOrWhiteSpace($userText) -and -not $hasFiles) { return }

        if (-not (Test-OllamaPort)) {
            Set-StatusUi "stopped" "Ollama is stopped"
            if ($script:StartOllamaBtn) { $script:StartOllamaBtn.IsEnabled = $true }
            [void](New-MessageBubble -Sender "System" -Text "Ollama is not running. Open Ollama > Start Ollama Server." -LightColor "#FEE2E2" -DarkColor "#451A1A")
            return
        }

        $displayText = $userText; $apiContent = $userText
        $images = New-Object System.Collections.ArrayList

        if ($hasFiles) {
            foreach ($fp in $script:AttachedFiles) {
                $fileName = [System.IO.Path]::GetFileName($fp)
                $ext = [System.IO.Path]::GetExtension($fp).ToLower()
                $isImage = @(".png", ".jpg", ".jpeg", ".bmp", ".gif") -contains $ext
                if ($isImage) {
                    try {
                        $bytes = [System.IO.File]::ReadAllBytes($fp)
                        [void]$images.Add([Convert]::ToBase64String($bytes))
                        $displayText += "`n[Attached Image: $fileName]"
                    } catch {}
                } else {
                    $fc = Read-FileSafely -FilePath $fp
                    $apiContent += "`n`n--- File: $fileName ---`n$fc`n------------------------"
                    $displayText += "`n[Attached File: $fileName]"
                }
            }
        }

        if ([string]::IsNullOrWhiteSpace($userText) -and $hasFiles) {
            $apiContent = "Please analyze the attached files. $apiContent"
            $displayText = $displayText.Trim()
        }

        $userEntry = @{ role = "user"; content = $apiContent; display = $displayText }
        if ($images.Count -gt 0) { $userEntry["images"] = @($images) }

        $script:InputBox.Clear()
        Clear-Attachment
        Send-ChatMessage -UserEntry $userEntry -DisplayText $displayText
    } catch {
        Write-SessionLog "Send-Message error: $($_.Exception.Message)" "ERROR"
    }
}

# ==================== Diagnostics ====================
function Show-Diagnostics {
    if ($script:DiagWindow -and $script:DiagWindow.IsVisible) { $script:DiagWindow.Activate(); return }
    [xml]$dxaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Ollama Diagnostics" Height="480" Width="780"
        WindowStartupLocation="CenterOwner" Background="#FAFAFA" FlowDirection="LeftToRight" FontFamily="Segoe UI">
    <Grid Margin="12">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <TextBlock Grid.Row="0" Text="Ollama Diagnostic Check" FontWeight="Bold" FontSize="14" Margin="0,0,0,8"/>
        <Border x:Name="DiagBorder" Grid.Row="1" BorderBrush="#E5E7EB" BorderThickness="1" Background="White" CornerRadius="8">
            <TextBox x:Name="LogBox" IsReadOnly="True" FontFamily="Consolas" FontSize="12" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap" Padding="10" BorderThickness="0" Background="Transparent"/>
        </Border>
        <Button Grid.Row="2" x:Name="CloseBtn" Content="Close" Width="100" Height="30" HorizontalAlignment="Right" Margin="0,10,0,0" Background="#E5E7EB" BorderThickness="0" Cursor="Hand"/>
    </Grid>
</Window>
"@
    $dr = New-Object System.Xml.XmlNodeReader $dxaml
    $script:DiagWindow = [Windows.Markup.XamlReader]::Load($dr)
    $script:DiagWindow.Owner = $script:Window
    Apply-DialogTheme -Win $script:DiagWindow
    $script:DiagLogBox = $script:DiagWindow.FindName("LogBox")
    $script:DiagLogBox.FontFamily = $script:CodeFontFamily
    $dclose = $script:DiagWindow.FindName("CloseBtn")
    $dclose.Background = Get-Brush2 "BtnBg"; $dclose.Foreground = Get-Brush2 "BtnText"
    $dclose.Add_Click({ $script:DiagWindow.Close() })
    $script:DiagWindow.Add_Loaded({
        $script:DiagLogBox.AppendText("Diagnostic started at $(Get-Date -Format 'HH:mm:ss')`r`n")
        $script:DiagLogBox.AppendText("Target: $($script:OllamaHost):$($script:OllamaPort)`r`n`r`n")
        $script:DiagState = "start"
        $script:DiagTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:DiagTimer.Interval = [TimeSpan]::FromMilliseconds(150)
        $script:DiagTimer.Add_Tick({
            switch ($script:DiagState) {
                "start" {
                    if (Test-OllamaPort) { $script:DiagLogBox.AppendText("[Step 1] TCP OK.`r`n"); $script:DiagState = "http" }
                    else { $script:DiagLogBox.AppendText("[Step 1] TCP FAILED.`r`n"); $script:DiagTimer.Stop() }
                }
                "http" {
                    $script:DiagPs = [PowerShell]::Create()
                    [void]$script:DiagPs.AddScript({
                        param($url)
                        try { return @{ ok = $true; data = (Invoke-RestMethod -Uri $url -Method Get -TimeoutSec 5) } }
                        catch { return @{ ok = $false; error = $_.Exception.Message } }
                    }).AddArgument($script:OllamaTagsUrl)
                    $script:DiagAsync = $script:DiagPs.BeginInvoke()
                    $script:DiagState = "waiting"
                }
                "waiting" {
                    if (-not $script:DiagAsync -or -not $script:DiagAsync.IsCompleted) { return }
                    try {
                        $r = $script:DiagPs.EndInvoke($script:DiagAsync)
                        try { $script:DiagPs.Dispose() } catch {}
                        $script:DiagPs = $null
                        if ($r.ok) {
                            $script:DiagLogBox.AppendText("[Step 2] HTTP OK.`r`n")
                            $names = @($r.data.models | ForEach-Object { $_.name })
                            $script:DiagLogBox.AppendText("  Models: $($names -join ', ')`r`n")
                            $script:DiagTimer.Stop()
                        } else {
                            $script:DiagLogBox.AppendText("[Step 2] HTTP FAILED: $($r.error)`r`n")
                            $script:DiagTimer.Stop()
                        }
                    } catch { $script:DiagLogBox.AppendText("[Step 2] Exception: $($_.Exception.Message)`r`n"); $script:DiagTimer.Stop() }
                    $script:DiagState = "done"
                }
            }
        })
        $script:DiagTimer.Start()
    })
    Invoke-SafeShowDialog -WindowObject $script:DiagWindow
}

# ==================== Event Wiring (Including Drag-Drop & Theme-Aware Hover) ====================
$script:SendButton.Add_Click({ Send-Message })
$script:StopButton.Add_Click({ Stop-Generation })
$script:AttachButton.Add_Click({ Attach-File })
$script:RemoveFileButton.Add_Click({ Clear-Attachment })
$script:NewChatButton.Add_Click({ New-ChatConversation; $script:FilePopup.IsOpen = $false })
$script:OpenChatButton.Add_Click({ Load-ChatConversation; $script:FilePopup.IsOpen = $false })
$script:SaveChatButton.Add_Click({ Save-ChatConversation; $script:FilePopup.IsOpen = $false })
$script:ExportButton.Add_Click({ Export-Chat; $script:FilePopup.IsOpen = $false })
$script:SaveLogButton.Add_Click({ Save-SessionLog; $script:FilePopup.IsOpen = $false })
$script:ExitButton.Add_Click({ $script:Window.Close() })
$script:StartOllamaBtn.Add_Click({ Start-OllamaServer; $script:OllamaPopup.IsOpen = $false })
$script:RefreshButton.Add_Click({ Show-Diagnostics; $script:OllamaPopup.IsOpen = $false })
$script:ModelsMenuButton.Add_Click({ Show-ManageModelsDialog; $script:OllamaPopup.IsOpen = $false })
$script:SettingsButton.Add_Click({ Show-SettingsWindow; $script:SettingsPopup.IsOpen = $false })
$script:ThemeButton.Add_Click({ Toggle-Theme; $script:SettingsPopup.IsOpen = $false })
$script:DirectionBtn.Add_Click({ Set-Direction (-not $script:IsRtl); Save-AppSettings; $script:SettingsPopup.IsOpen = $false })
$script:CodePreviewMenuBtn.Add_Click({ Toggle-CodePreview; $script:SettingsPopup.IsOpen = $false })
$script:OpenPreviewButton.Add_Click({ Open-CodePreview })
$script:SavePreviewButton.Add_Click({ Save-CodePreview })
$script:SaveAllButton.Add_Click({ Save-AllCode })

$script:MenuFileBtn.Add_Click({ $script:FilePopup.IsOpen = $true })
$script:MenuOllamaBtn.Add_Click({ $script:OllamaPopup.IsOpen = $true })
$script:MenuSettingsBtn.Add_Click({ $script:SettingsPopup.IsOpen = $true })
$script:MenuClearBtn.Add_Click({ Clear-ChatAction })
$script:HeaderThemeBtn.Add_Click({ Toggle-Theme })
$script:HeaderDirBtn.Add_Click({ Set-Direction (-not $script:IsRtl); Save-AppSettings })

foreach ($hb in @($script:MenuFileBtn, $script:MenuOllamaBtn, $script:MenuSettingsBtn, $script:MenuClearBtn)) {
    $hb.Add_MouseEnter({ param($s, $e) $s.Background = Get-Brush2 "HoverBg"; $s.Foreground = Get-Brush2 "HoverText" })
    $hb.Add_MouseLeave({ param($s, $e) $s.Background = [System.Windows.Media.Brushes]::Transparent; $s.Foreground = Get-Brush2 "TextMuted" })
}

$dragOverHandler = {
    param($s, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        $e.Effects = [System.Windows.DragDropEffects]::Copy
    } else {
        $e.Effects = [System.Windows.DragDropEffects]::None
    }
    $e.Handled = $true
}
$dropHandler = {
    param($s, $e)
    if ($e.Data.GetDataPresent([System.Windows.DataFormats]::FileDrop)) {
        $files = $e.Data.GetData([System.Windows.DataFormats]::FileDrop)
        foreach ($f in $files) { Add-AttachmentFile $f }
        Update-AttachmentIndicator
        $e.Handled = $true
    }
}
$script:ChatContainerBorder.Add_PreviewDragOver($dragOverHandler)
$script:ChatContainerBorder.Add_Drop($dropHandler)
$script:InputBox.Add_PreviewDragOver($dragOverHandler)
$script:InputBox.Add_Drop($dropHandler)

$script:InputBox.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Enter) {
        $ctrl = ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0
        $shift = ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0
        if ($script:SendWithCtrlEnter) {
            if ($ctrl -and -not $shift) { $e.Handled = $true; Send-Message }
        } else {
            if (-not $shift -and -not $ctrl) { $e.Handled = $true; Send-Message }
        }
    }
})

$script:ChatScroll.Add_ScrollChanged({
    param($s, $e)
    if ($s.VerticalOffset -lt ($s.ScrollableHeight - 30)) { $script:UserIsScrollingUp = $true }
    else { $script:UserIsScrollingUp = $false }
})

function Update-InputHint {
    if ($script:SendWithCtrlEnter) { $script:InputHintText.Text = "Ctrl+Enter to send - Enter for new line (Drag & drop files supported)" }
    else { $script:InputHintText.Text = "Enter to send - Shift+Enter for new line (Drag & drop files supported)" }
}

# ==================== Startup ====================
$script:DirectionBtn.Content = if ($script:IsRtl) { "Toggle Text Direction (Currently: RTL)" } else { "Toggle Text Direction (Currently: LTR)" }
$script:ThemeButton.Content  = if ($script:IsDarkMode) { "Toggle Theme (Currently: Dark)" } else { "Toggle Theme (Currently: Light)" }
Apply-Typography
Apply-ThemeVisuals
Apply-CodePreviewVisibility
Set-Direction $script:IsRtl
Update-InputHint
Show-EmptyState

$script:Window.Dispatcher.Add_UnhandledException({
    param($s, $e)
    try { Write-SessionLog "UI exception recovered: $($e.Exception.Message)" "ERROR" } catch {}
    $e.Handled = $true
})

$script:Window.Add_Loaded({
    try {
        Update-OllamaStatus | Out-Null
        $script:InputBox.Focus() | Out-Null
        $null = Refresh-ModelsList
    } catch { Write-SessionLog "Startup error: $($_.Exception.Message)" "ERROR" }
})

Invoke-SafeShowDialog -WindowObject $script:Window
