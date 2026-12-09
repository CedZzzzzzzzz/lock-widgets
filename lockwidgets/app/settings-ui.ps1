# The Lock Widgets settings window (desktop shortcut / settings.bat). WPF from Windows itself, no installs.
# It edits settings.txt and tasks.txt (keeping their notes), connects Claude Code and GitHub, finds the
# weather place, copies a new wallpaper, then runs update.ps1 and shows the new lock screen picture.
# -SelfTest -Shot <png>: build the window off screen, save a picture of it, run a scripted save, exit.
# Must run with -STA. PowerShell 5.1 compatible.
param([string]$Root = (Split-Path -Parent $PSScriptRoot), [switch]$SelfTest, [string]$Shot = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
# Own taskbar identity: otherwise Windows groups this window under powershell.exe and shows the PowerShell icon
try {
    Add-Type -Namespace LwShell -Name AppId -MemberDefinition '[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);'
    [void][LwShell.AppId]::SetCurrentProcessExplicitAppUserModelID('LockWidgets.Settings')
} catch { }
. (Join-Path $PSScriptRoot 'settings.ps1')
$settingsPath = Join-Path $Root 'settings.txt'
$tasksPath = Join-Path $Root 'tasks.txt'
$Utf8 = New-Object Text.UTF8Encoding $false
$S = Read-Settings $settingsPath

$spotKeys = @('top-left', 'top-middle', 'top-right', 'below-clock', 'middle-left', 'middle-right', 'bottom-left', 'bottom-middle', 'bottom-right')
$spotNames = @('Top left', 'Top middle', 'Top right', 'Under the clock', 'Middle left', 'Middle right', 'Bottom left', 'Bottom middle', 'Bottom right')
# k = name in show / <k>_place, p = default spot (none: no place setting)
$Widgets = @(
    @{ k = 'claude'; n = 'Claude usage'; p = 'below-clock' }, @{ k = 'codex'; n = 'Codex usage'; p = 'below-clock' },
    @{ k = 'grok'; n = 'Grok usage'; p = 'below-clock' }, @{ k = 'music'; n = 'Music (Spotify)'; p = 'top-left' },
    @{ k = 'weather'; n = 'Weather'; p = 'top-left' }, @{ k = 'notifications'; n = 'Notifications'; p = 'top-right' },
    @{ k = 'system'; n = 'CPU and memory'; p = 'top-right' }, @{ k = 'battery'; n = 'Battery'; p = 'top-right' },
    @{ k = 'tasks'; n = 'Tasks'; p = 'bottom-left' }, @{ k = 'meeting'; n = 'Next calendar event'; p = 'bottom-left' },
    @{ k = 'github'; n = 'GitHub'; p = 'bottom-right' },
    @{ k = 'streak'; n = 'GitHub streak'; p = 'bottom-left' }, @{ k = 'world'; n = 'World clocks'; p = 'top-middle' },
    @{ k = 'pet'; n = 'Pet'; p = '' }, @{ k = 'clock'; n = 'Clock (desktop only; Windows draws it on the lock screen)'; p = '' }
)

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Lock Widgets" Width="1180" Height="780" MinWidth="900" MinHeight="560" WindowStartupLocation="CenterScreen"
        Background="#F3F3F3" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" Foreground="#1B1B1F">
  <Window.Resources>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="White"/><Setter Property="CornerRadius" Value="8"/><Setter Property="Padding" Value="18,14"/>
      <Setter Property="Margin" Value="0,0,0,12"/><Setter Property="BorderBrush" Value="#E5E5E5"/><Setter Property="BorderThickness" Value="1"/>
    </Style>
    <Style x:Key="H" TargetType="TextBlock"><Setter Property="FontSize" Value="15"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Margin" Value="0,0,0,10"/></Style>
    <Style x:Key="Note" TargetType="TextBlock"><Setter Property="Foreground" Value="#616161"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="FontSize" Value="12"/></Style>
    <Style TargetType="Button"><Setter Property="Padding" Value="14,5"/><Setter Property="MinHeight" Value="30"/></Style>
    <Style TargetType="TextBox"><Setter Property="Padding" Value="4,4"/><Setter Property="VerticalContentAlignment" Value="Center"/></Style>
    <Style TargetType="ComboBox"><Setter Property="Padding" Value="8,5"/></Style>
  </Window.Resources>
  <Grid Margin="20">
    <Grid.ColumnDefinitions><ColumnDefinition Width="520"/><ColumnDefinition Width="20"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <ScrollViewer VerticalScrollBarVisibility="Auto" Padding="0,0,8,0">
      <StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Screen"/>
          <StackPanel Orientation="Horizontal">
            <RadioButton x:Name="ScrLock" GroupName="Scr" Content="Lock screen" IsChecked="True" Margin="0,0,24,0"/>
            <RadioButton x:Name="ScrHome" GroupName="Scr" Content="Home screen (desktop widgets)"/>
          </StackPanel>
          <TextBlock x:Name="ScrNote" Style="{StaticResource Note}" Margin="0,8,0,0" Text="Theme and widgets below are for the lock screen."/>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Look"/>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="120"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition/><RowDefinition/><RowDefinition/><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
            <TextBlock Text="Theme" VerticalAlignment="Center"/>
            <ComboBox x:Name="ThemeBox" Grid.Column="1" Margin="0,0,0,8"><ComboBoxItem Content="Pills (dark capsules)"/><ComboBoxItem Content="Terminal (dark screen, mono text)"/></ComboBox>
            <TextBlock x:Name="LayoutLabel" Grid.Row="1" Text="Layout" VerticalAlignment="Center" Visibility="Collapsed"/>
            <StackPanel x:Name="LayoutPanel" Grid.Row="1" Grid.Column="1" Orientation="Horizontal" Margin="0,0,0,8" Visibility="Collapsed">
              <Button x:Name="LayoutRight" Content="Right side (clear of desktop icons)"/>
              <Button x:Name="LayoutWhole" Content="Whole screen" Margin="8,0,0,0"/>
            </StackPanel>
            <TextBlock Grid.Row="2" Text="Music widget" VerticalAlignment="Center"/>
            <ComboBox x:Name="MusicBox" Grid.Row="2" Grid.Column="1"><ComboBoxItem Content="Compact (one line)"/><ComboBoxItem Content="Large (cover, progress bar)"/></ComboBox>
            <TextBlock Grid.Row="4" Text="Widget size" VerticalAlignment="Center" Margin="0,8,0,0"/>
            <ComboBox x:Name="SizeBox" Grid.Row="4" Grid.Column="1" Margin="0,8,0,0" ToolTip="Lock screen widgets and text, for smaller or high-resolution screens"><ComboBoxItem Content="Auto (follows Windows display scaling)"/><ComboBoxItem Content="Normal"/><ComboBoxItem Content="Bigger (+15%)"/><ComboBoxItem Content="Biggest (+30%)"/></ComboBox>
            <TextBlock Grid.Row="3" Text="Live lock screen" VerticalAlignment="Center" Margin="0,8,0,0"/>
            <ComboBox x:Name="LockLiveBox" Grid.Row="3" Grid.Column="1" Margin="0,8,0,0" ToolTip="While the PC is locked and the screen is on, the lock screen is redrawn this often. Needs the desktop widgets app running."><ComboBoxItem Content="Off (every few minutes)"/><ComboBoxItem Content="Every 3 seconds"/><ComboBoxItem Content="Every 5 seconds"/><ComboBoxItem Content="Every 7 seconds"/></ComboBox>
          </Grid>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Desktop"/>
          <CheckBox x:Name="DeskOn" Content="Live widgets on the desktop (clock, music, usage... update every few seconds)" Margin="0,0,0,8"/>
          <CheckBox x:Name="DeskPet" Content="Pet walks along the taskbar, on top of your windows"/>
          <DockPanel Margin="0,10,0,0">
            <TextBlock DockPanel.Dock="Left" Text="Notification summary" Width="150" VerticalAlignment="Center"/>
            <ComboBox x:Name="OllamaBox" ToolTip="The Ollama model that writes the one-line summary, or Off"/>
          </DockPanel>
          <TextBlock x:Name="OllamaNote" Style="{StaticResource Note}" Margin="0,4,0,0"/>
          <TextBlock Style="{StaticResource Note}" Margin="0,8,0,0" Text="The lock screen is a picture Windows shows; it updates when you lock the PC and every few minutes. The desktop widgets are live. Right-click the Lock Widgets icon in the tray (near the clock) to hide them or quit."/>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Pet"/>
          <DockPanel>
            <Border DockPanel.Dock="Left" Width="104" Height="104" Background="#1B1B1F" CornerRadius="6">
              <Image x:Name="PetThumb" Width="96" Height="96" RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            </Border>
            <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
              <ComboBox x:Name="PetBox" Width="240" HorizontalAlignment="Left"/>
              <TextBlock Style="{StaticResource Note}" Margin="0,8,0,0" Text="Shown on the lock screen and, if turned on above, walking along the taskbar."/>
            </StackPanel>
          </DockPanel>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Notifications"/>
          <TextBlock Style="{StaticResource Note}" Margin="0,0,0,8" Text="Tick the apps whose notifications count. They come from the Windows notification center, so a notification you dismiss stops counting. Gmail or Facebook in Chrome show as Google Chrome; install them as apps from Chrome (the install icon in the address bar) to list them on their own."/>
          <WrapPanel x:Name="NotifApps"/>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Widgets"/>
          <TextBlock Style="{StaticResource Note}" Margin="0,0,0,8" x:Name="WidgetsNote" Text="Tick what you want on the lock screen and pick where it goes. Places apply to the Pills theme. A widget with nothing to show stays hidden."/>
          <Grid x:Name="WidgetGrid"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="190"/></Grid.ColumnDefinitions></Grid>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Connections"/>
          <TextBlock Text="Claude" FontWeight="SemiBold"/>
          <DockPanel Margin="0,4,0,12">
            <Button x:Name="ClaudeBtn" DockPanel.Dock="Right" Content="Connect" Margin="10,0,0,0" VerticalAlignment="Top"/>
            <TextBlock x:Name="ClaudeStatus" Style="{StaticResource Note}"/>
          </DockPanel>
          <TextBlock Text="GitHub" FontWeight="SemiBold"/>
          <DockPanel Margin="0,4,0,6">
            <Button x:Name="GhBtn" DockPanel.Dock="Right" Content="Connect" Margin="10,0,0,0" VerticalAlignment="Top"/>
            <TextBlock x:Name="GhStatus" Style="{StaticResource Note}"/>
          </DockPanel>
          <StackPanel x:Name="GhPastePanel" Visibility="Collapsed" Margin="0,0,0,6">
            <TextBlock Style="{StaticResource Note}" Text="GitHub opened in your browser. Scroll down, click Generate token, copy it and paste it here."/>
            <DockPanel Margin="0,6,0,0">
              <Button x:Name="GhSave" DockPanel.Dock="Right" Content="Save token" Margin="10,0,0,0"/>
              <PasswordBox x:Name="GhToken" Padding="4,4"/>
            </DockPanel>
          </StackPanel>
          <DockPanel Margin="0,0,0,12">
            <TextBlock DockPanel.Dock="Left" Text="Repository for CI status" Width="170" VerticalAlignment="Center" Foreground="#616161"/>
            <TextBox x:Name="GhRepo" ToolTip="owner/name, optional"/>
          </DockPanel>
          <TextBlock Text="Spotify" FontWeight="SemiBold"/>
          <DockPanel Margin="0,4,0,6">
            <Button x:Name="SpBtn" DockPanel.Dock="Right" Content="Connect" Margin="10,0,0,0" VerticalAlignment="Top"/>
            <TextBlock x:Name="SpStatus" Style="{StaticResource Note}"/>
          </DockPanel>
          <StackPanel x:Name="SpPastePanel" Visibility="Collapsed" Margin="0,0,0,6">
            <TextBlock Style="{StaticResource Note}" Text="Spotify's developer page opened in your browser (log in if asked). Click Create app. Name: Lock Widgets. Description: anything. Redirect URI: http://127.0.0.1:8974/callback then click Add. Tick Web API, agree, Save. Then copy the Client ID from the app's page and paste it here."/>
            <DockPanel Margin="0,6,0,0">
              <Button x:Name="SpSignIn" DockPanel.Dock="Right" Content="Sign in to Spotify" Margin="10,0,0,0"/>
              <TextBox x:Name="SpClient" Padding="4,4" ToolTip="Client ID (32 letters and numbers)"/>
            </DockPanel>
          </StackPanel>
          <TextBlock Text="Todoist" FontWeight="SemiBold"/>
          <DockPanel Margin="0,4,0,6">
            <Button x:Name="TdBtn" DockPanel.Dock="Right" Content="Connect" Margin="10,0,0,0" VerticalAlignment="Top"/>
            <TextBlock x:Name="TdStatus" Style="{StaticResource Note}"/>
          </DockPanel>
          <StackPanel x:Name="TdPastePanel" Visibility="Collapsed" Margin="0,0,0,6">
            <TextBlock Style="{StaticResource Note}" Text="Todoist opened in your browser (Settings, Integrations, Developer). Copy the API token and paste it here."/>
            <DockPanel Margin="0,6,0,0">
              <Button x:Name="TdSave" DockPanel.Dock="Right" Content="Save token" Margin="10,0,0,0"/>
              <PasswordBox x:Name="TdToken" Padding="4,4"/>
            </DockPanel>
          </StackPanel>
          <TextBlock Text="Google Calendar" FontWeight="SemiBold" Margin="0,6,0,0"/>
          <DockPanel Margin="0,4,0,6">
            <Button x:Name="CalBtn" DockPanel.Dock="Right" Content="Connect" Margin="10,0,0,0" VerticalAlignment="Top"/>
            <TextBlock x:Name="CalStatus" Style="{StaticResource Note}"/>
          </DockPanel>
          <StackPanel x:Name="CalPastePanel" Visibility="Collapsed" Margin="0,0,0,6">
            <TextBlock Style="{StaticResource Note}" Text="Google Calendar settings opened in your browser. On the left under Settings for my calendars, click your calendar, then Integrate calendar. Copy the Secret address in iCal format and paste it here. Anyone with that address can read the calendar, so it is saved encrypted."/>
            <DockPanel Margin="0,6,0,0">
              <Button x:Name="CalSave" DockPanel.Dock="Right" Content="Save address" Margin="10,0,0,0"/>
              <PasswordBox x:Name="CalUrl" Padding="4,4"/>
            </DockPanel>
          </StackPanel>
          <TextBlock Text="Grok" FontWeight="SemiBold" Margin="0,6,0,0"/>
          <TextBlock Style="{StaticResource Note}" Margin="0,2,0,6" Text="Grok has no way to read your usage, so type the % from grok.com. Leave blank to hide."/>
          <StackPanel Orientation="Horizontal">
            <TextBlock Text="Today %" VerticalAlignment="Center" Margin="0,0,8,0"/><TextBox x:Name="GrokDay" Width="60"/>
            <TextBlock Text="This month %" VerticalAlignment="Center" Margin="20,0,8,0"/><TextBox x:Name="GrokMonth" Width="60"/>
          </StackPanel>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Weather"/>
          <DockPanel>
            <Button x:Name="CityHere" DockPanel.Dock="Right" Content="Use my location" Margin="8,0,0,0"/>
            <Button x:Name="CityFind" DockPanel.Dock="Right" Content="Find" Margin="10,0,0,0"/>
            <TextBox x:Name="CityBox" ToolTip="Your city"/>
          </DockPanel>
          <TextBlock x:Name="CityResult" Style="{StaticResource Note}" Margin="0,6,0,0"/>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="World clocks"/>
          <TextBlock Style="{StaticResource Note}" Margin="0,0,0,8" Text="Shown on the Terminal theme. Your city uses this PC's time; the others show their time and the difference from yours."/>
          <DockPanel Margin="0,0,0,10">
            <TextBlock DockPanel.Dock="Left" Text="Your city" Width="90" VerticalAlignment="Center"/>
            <ComboBox x:Name="HomeCity" IsEditable="True" IsTextSearchEnabled="True"/>
          </DockPanel>
          <DockPanel>
            <StackPanel DockPanel.Dock="Right" Margin="8,0,0,0">
              <Button x:Name="ClockUp" Content="Up" Margin="0,0,0,6"/>
              <Button x:Name="ClockDown" Content="Down" Margin="0,0,0,6"/>
              <Button x:Name="ClockRemove" Content="Remove"/>
            </StackPanel>
            <ListBox x:Name="ClockList" Height="132"/>
          </DockPanel>
          <DockPanel Margin="0,8,0,0">
            <Button x:Name="ClockAdd" DockPanel.Dock="Right" Content="Add" Margin="8,0,0,0"/>
            <ComboBox x:Name="ClockPick" IsEditable="True" IsTextSearchEnabled="True" ToolTip="Type a city or country"/>
          </DockPanel>
          <TextBlock x:Name="ClockNote" Style="{StaticResource Note}" Margin="0,6,0,0"/>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Wallpaper"/>
          <DockPanel>
            <Border DockPanel.Dock="Left" Width="160" Height="90" Background="#E5E5E5" CornerRadius="6" ClipToBounds="True">
              <Image x:Name="WallThumb" Stretch="UniformToFill"/>
            </Border>
            <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
              <Button x:Name="WallBtn" Content="Choose a picture" HorizontalAlignment="Left"/>
              <TextBlock x:Name="WallName" Style="{StaticResource Note}" Margin="0,6,0,0"/>
            </StackPanel>
          </DockPanel>
        </StackPanel></Border>

        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource H}" Text="Tasks"/>
          <TextBlock x:Name="TasksNote" Style="{StaticResource Note}" Margin="0,0,0,6" Text="One task per line. Put [x] in front of a finished one; the pet is happy when you finish a task."/>
          <TextBox x:Name="TasksBox" AcceptsReturn="True" Height="130" VerticalContentAlignment="Top" VerticalScrollBarVisibility="Auto" TextWrapping="NoWrap" FontFamily="Cascadia Mono, Consolas"/>
        </StackPanel></Border>
      </StackPanel>
    </ScrollViewer>

    <Grid Grid.Column="2">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <TextBlock x:Name="PreviewLabel" Style="{StaticResource H}" Text="Your lock screen"/>
      <Border Grid.Row="1" Background="#1B1B1F" CornerRadius="8" ClipToBounds="True" VerticalAlignment="Top">
        <Grid>
          <Image x:Name="Preview" Stretch="Uniform"/>
          <TextBlock x:Name="PreviewNote" Foreground="#C8C8C8" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="30,120" TextWrapping="Wrap" TextAlignment="Center"
                     Text="Click Save and update to draw your lock screen."/>
        </Grid>
      </Border>
      <StackPanel Grid.Row="2" Margin="0,14,0,0">
        <TextBlock x:Name="Status" Style="{StaticResource Note}" FontSize="13" Margin="0,0,0,10"/>
        <StackPanel Orientation="Horizontal">
          <Button x:Name="SaveBtn" Content="Save and update lock screen" Background="#0067C0" Foreground="White" BorderBrush="#0067C0" FontWeight="SemiBold" Padding="18,7"/>
          <Button x:Name="FolderBtn" Content="Open folder" Margin="10,0,0,0"/>
        </StackPanel>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Parse($xaml)
try { $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri (Join-Path $PSScriptRoot 'lockwidgets.ico'))) } catch { }
$ui = @{}
foreach ($n in 'ScrLock', 'ScrHome', 'ScrNote', 'WidgetsNote', 'LayoutLabel', 'LayoutPanel', 'LayoutRight', 'LayoutWhole','DeskOn', 'DeskPet', 'OllamaBox', 'OllamaNote', 'PetThumb', 'PetBox', 'NotifApps', 'ThemeBox','MusicBox', 'LockLiveBox', 'SizeBox', 'WidgetGrid', 'ClaudeBtn', 'ClaudeStatus', 'GhBtn', 'GhStatus', 'GhPastePanel', 'GhSave', 'GhToken', 'GhRepo',
    'GrokDay', 'GrokMonth', 'SpBtn', 'SpStatus', 'SpPastePanel', 'SpSignIn', 'SpClient', 'TdBtn', 'TdStatus', 'TdPastePanel', 'TdSave', 'TdToken', 'CalBtn', 'CalStatus', 'CalPastePanel', 'CalSave', 'CalUrl', 'TasksNote', 'HomeCity', 'ClockList', 'ClockUp', 'ClockDown', 'ClockRemove', 'ClockAdd', 'ClockPick', 'ClockNote', 'CityFind', 'CityHere', 'PreviewLabel','CityBox', 'CityResult', 'WallThumb', 'WallBtn', 'WallName', 'TasksBox', 'Preview', 'PreviewNote', 'Status', 'SaveBtn', 'FolderBtn') {
    $ui[$n] = $win.FindName($n)
}

function Set-Status([string]$msg, [bool]$bad = $false) {
    $ui.Status.Text = $msg
    $c = '#616161'; if ($bad) { $c = '#C42B1C' }
    $ui.Status.Foreground = (New-Object Windows.Media.BrushConverter).ConvertFromString($c)
}

# Loads a picture without locking the file (update.ps1 deletes old lock_*.png files)
function Get-Bitmap([string]$path, [int]$width = 0) {
    $b = New-Object Windows.Media.Imaging.BitmapImage
    $b.BeginInit(); $b.CacheOption = 'OnLoad'; $b.CreateOptions = 'IgnoreImageCache'
    if ($width) { $b.DecodePixelWidth = $width }
    $b.UriSource = New-Object Uri $path; $b.EndInit(); $b.Freeze()
    $b
}

function Show-LatestLockScreen {
    $png = Get-ChildItem (Join-Path $Root 'output') -Filter 'lock_*.png' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
    if ($png) { $ui.Preview.Source = Get-Bitmap $png.FullName 1400; $ui.PreviewNote.Visibility = 'Collapsed' }
    $png
}

# ---------- fill in from settings.txt ----------

$ui.ThemeBox.SelectedIndex = [int]([string]$S.theme -eq 'terminal')
$ui.DeskOn.IsChecked = (Get-SettingBool $S.desktop $true)
$ui.DeskPet.IsChecked = (Get-SettingBool $S.desktop_pet $true)
# Ollama: Off, then the models installed in the local Ollama (plus the saved one if Ollama is not running now)
$script:ollamaModels = @('')
$ollamaUp = $false
try { $tags = Invoke-RestMethod 'http://127.0.0.1:11434/api/tags' -TimeoutSec 2; $ollamaUp = $true; $script:ollamaModels += @($tags.models | ForEach-Object { [string]$_.name } | Where-Object { $_ }) } catch { }
$curModel = ([string]$S.ollama_model).Trim()
if ($curModel -and $script:ollamaModels -notcontains $curModel) { $script:ollamaModels += $curModel }
foreach ($m in $script:ollamaModels) { [void]$ui.OllamaBox.Items.Add($(if ($m) { $m } else { 'Off' })) }
$ui.OllamaBox.SelectedIndex = [Math]::Max(0, [array]::IndexOf($script:ollamaModels, $curModel))
if ($ollamaUp) { $ui.OllamaNote.Text = 'One line about your unread notifications, written on this PC by Ollama (nothing is sent online). Desktop, Pills theme: click the notifications pill to see it.' }
else { $ui.OllamaNote.Text = 'Ollama is not running or not installed (ollama.com). The summary is written on this PC by Ollama; nothing is sent online.' }
$ui.MusicBox.SelectedIndex = [int](@('card', 'block') -contains ([string]$S.music_style).ToLower())
$ui.SizeBox.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@('auto', '100', '115', '130'), ([string]$S.widget_size).Trim().ToLower()))
$ui.LockLiveBox.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@('off', '3', '5', '7'), ([string]$S.lock_live).Trim()))

# pets: every pets\<id>\<id>.json; the picture beside the list plays the idle strip
$script:pets = @(Get-ChildItem (Join-Path $Root 'pets') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $jp = Join-Path $_.FullName "$($_.Name).json"
    if (Test-Path $jp) { try { $j = ConvertFrom-Json ([IO.File]::ReadAllText($jp)); @{ id = $_.Name; name = [string]$j.name; kind = [string]$j.type; dir = $_.FullName; json = $j } } catch { } }
})
foreach ($p in $script:pets) { [void]$ui.PetBox.Items.Add($(if ($p.kind) { "$($p.name) ($($p.kind))" } else { $p.name })) }
$ui.PetBox.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($script:pets | ForEach-Object { $_.id }), ([string]$S.pet).Trim().ToLowerInvariant()))
$script:petFrames = @(); $script:petFrame = 0
$petTimer = New-Object Windows.Threading.DispatcherTimer
$petTimer.Add_Tick({ if ($script:petFrames.Count) { $script:petFrame = ($script:petFrame + 1) % $script:petFrames.Count; $ui.PetThumb.Source = $script:petFrames[$script:petFrame] } })
function Show-Pet {
    $petTimer.Stop(); $script:petFrames = @(); $ui.PetThumb.Source = $null
    $p = $script:pets[$ui.PetBox.SelectedIndex]; if (-not $p) { return }
    try {
        $idle = $p.json.states.idle; $fw = [int]$p.json.frame_size[0]; $fh = [int]$p.json.frame_size[1]
        $strip = Get-Bitmap (Join-Path $p.dir ([string]$idle.file))
        $n = [Math]::Max(1, [int]$idle.frames)
        $script:petFrames = @(for ($i = 0; $i -lt $n; $i++) { New-Object Windows.Media.Imaging.CroppedBitmap $strip, (New-Object Windows.Int32Rect ($i * $fw), 0, $fw, $fh) })
        $script:petFrame = 0; $ui.PetThumb.Source = $script:petFrames[0]
        $petTimer.Interval = [TimeSpan]::FromMilliseconds([Math]::Max(60, [int](Get-SettingNumber $idle.duration_ms 160)))
        if ($n -gt 1) { $petTimer.Start() }
    } catch { }
}
Show-Pet
$ui.PetBox.Add_SelectionChanged({ Show-Pet; Request-Preview })

# notification apps: the usual ones, the ones ticked now, and every app seen on this PC (collect.ps1 lists them)
$notifWant = @(([string]$S.notif_apps) -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$notifAll = $notifWant -contains 'all'
$names = @(([string]$script:SettingDefaults.notif_apps) -split ',' | ForEach-Object { $_.Trim() }) + @($notifWant | Where-Object { $_ -ne 'all' })
$seenPath = Join-Path $Root 'output\notif_apps.json'
if (Test-Path $seenPath) { try { $j = ConvertFrom-Json ([IO.File]::ReadAllText($seenPath)); $names += @($j) } catch { } }
$script:notifBoxes = @()
foreach ($nm in @($names | Where-Object { $_ } | Sort-Object -Unique)) {
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Content = $nm; $cb.Margin = '0,4,18,4'; $cb.MinWidth = 140
    $cb.IsChecked = ($notifAll -or @($notifWant | Where-Object { $_ -eq $nm }).Count -gt 0)
    $cb.Add_Checked({ Request-Preview }); $cb.Add_Unchecked({ Request-Preview })
    [void]$ui.NotifApps.Children.Add($cb); $script:notifBoxes += $cb
}

$rows = [ordered]@{}
$r = 0
foreach ($w in $Widgets) {
    $ui.WidgetGrid.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition))
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Content = $w.n; $cb.IsChecked = (Test-Shown $S $w.k); $cb.VerticalAlignment = 'Center'; $cb.Margin = '0,5,0,5'
    [Windows.Controls.Grid]::SetRow($cb, $r); [void]$ui.WidgetGrid.Children.Add($cb)
    $combo = $null
    if ($w.p) {
        $combo = New-Object Windows.Controls.ComboBox
        foreach ($sn in $spotNames) { [void]$combo.Items.Add($sn) }
        $i = [array]::IndexOf($spotKeys, ([string]$S["$($w.k)_place"]).Trim().ToLowerInvariant())
        if ($i -lt 0) { $i = [array]::IndexOf($spotKeys, $w.p) }
        $combo.SelectedIndex = $i; $combo.Margin = '0,3,0,3'
        [Windows.Controls.Grid]::SetRow($combo, $r); [Windows.Controls.Grid]::SetColumn($combo, 1); [void]$ui.WidgetGrid.Children.Add($combo)
    }
    $rows[$w.k] = @{ cb = $cb; combo = $combo; default = $w.p }
    $r++
}
# Two layouts, lock and home; the Theme box and the widget list show the one picked under Screen
$H = Get-HomeSettings $S
function New-Layout($set) {
    $l = @{ theme = [int]([string]$set.theme -eq 'terminal'); on = @{}; spot = @{} }
    foreach ($w in $Widgets) {
        $l.on[$w.k] = (Test-Shown $set $w.k)
        if ($w.p) { $i = [array]::IndexOf($spotKeys, ([string]$set["$($w.k)_place"]).Trim().ToLowerInvariant()); if ($i -lt 0) { $i = [array]::IndexOf($spotKeys, $w.p) }; $l.spot[$w.k] = $i }
    }
    $l
}
$script:layouts = @{ lock = (New-Layout $S); home = (New-Layout $H) }
$script:screen = 'lock'; $script:loading = $false
function Save-Layout {
    $l = $script:layouts[$script:screen]
    $l.theme = $ui.ThemeBox.SelectedIndex
    foreach ($k in $rows.Keys) { $l.on[$k] = [bool]$rows[$k].cb.IsChecked; if ($rows[$k].combo) { $l.spot[$k] = $rows[$k].combo.SelectedIndex } }
}
function Show-Layout([string]$which) {
    $script:loading = $true
    $script:screen = $which; $l = $script:layouts[$which]
    $ui.ThemeBox.SelectedIndex = $l.theme
    foreach ($k in $rows.Keys) { $rows[$k].cb.IsChecked = $l.on[$k]; if ($rows[$k].combo) { $rows[$k].combo.SelectedIndex = $l.spot[$k] } }
    if ($which -eq 'home') { $ui.SaveBtn.Content = 'Save and update home screen' } else { $ui.SaveBtn.Content = 'Save and update lock screen' }
    $vis = 'Collapsed'; if ($which -eq 'home') { $vis = 'Visible' }
    $ui.LayoutLabel.Visibility = $vis; $ui.LayoutPanel.Visibility = $vis
    if ($which -eq 'home') {
        $ui.ScrNote.Text = 'Theme and widgets below are for the live widgets on your desktop. The right side keeps your desktop icons clear.'
        $ui.WidgetsNote.Text = 'Tick what you want on the desktop and pick where it goes. Places apply to the Pills theme.'
    } else {
        $ui.ScrNote.Text = 'Theme and widgets below are for the lock screen.'
        $ui.WidgetsNote.Text = 'Tick what you want on the lock screen and pick where it goes. Places apply to the Pills theme. A widget with nothing to show stays hidden.'
    }
    $script:loading = $false
}
$ui.ScrLock.Add_Checked({ if ($script:screen -ne 'lock') { Save-Layout; Show-Layout 'lock'; Request-Preview } })
$ui.ScrHome.Add_Checked({ if ($script:screen -ne 'home') { Save-Layout; Show-Layout 'home'; Request-Preview } })

# home screen layouts: fill every widget's place at once (the person can still change each one after)
function Set-HomeLayout([string]$name) {
    $set = $script:HomeLayouts[$name]
    foreach ($k in $rows.Keys) { if ($rows[$k].combo -and $set[$k]) { $rows[$k].combo.SelectedIndex = [array]::IndexOf($spotKeys, $set[$k]) } }
    if ($ui.ThemeBox.SelectedIndex -ne 0) { $ui.ThemeBox.SelectedIndex = 0 }   # places only apply to Pills
    Request-Preview
}
$ui.LayoutRight.Add_Click({ Set-HomeLayout 'right' })
$ui.LayoutWhole.Add_Click({ Set-HomeLayout 'whole' })

# places only exist on the Pills theme
$ui.ThemeBox.Add_SelectionChanged({ foreach ($v in $rows.Values) { if ($v.combo) { $v.combo.IsEnabled = ($ui.ThemeBox.SelectedIndex -eq 0) } } })
foreach ($v in $rows.Values) { if ($v.combo) { $v.combo.IsEnabled = ($ui.ThemeBox.SelectedIndex -eq 0) } }

$ui.GhRepo.Text = [string]$S.github_repo
$ui.GrokDay.Text = [string]$S.grok_day
$ui.GrokMonth.Text = [string]$S.grok_month
$ui.CityBox.Text = [string]$S.weather_city
$script:weather = @{ city = [string]$S.weather_city; lat = [string]$S.weather_lat; lon = [string]$S.weather_lon }
if ($S.weather_lat -ne '') { $ui.CityResult.Text = "Using $($S.weather_lat), $($S.weather_lon)" + $(if ($S.weather_city) { " ($($S.weather_city))" } else { '' }) }
else { $ui.CityResult.Text = 'Weather is off. Type your city and click Find.' }
if (Test-Path $tasksPath) { $ui.TasksBox.Text = [IO.File]::ReadAllText($tasksPath).TrimEnd() }

$script:wallpaper = [string]$S.wallpaper
function Show-Wallpaper {
    $p = Join-Path $Root $script:wallpaper
    $ui.WallName.Text = $script:wallpaper
    if ($script:wallpaper -and (Test-Path -LiteralPath $p)) { try { $ui.WallThumb.Source = Get-Bitmap $p 320 } catch { } }
    else { $ui.WallThumb.Source = $null; $ui.WallName.Text = 'No picture yet' }
}
Show-Wallpaper

# ---------- connections ----------

function Get-ClaudeSettingsFile {
    $dir = $env:CLAUDE_CONFIG_DIR; if (-not $dir) { $dir = Join-Path $HOME '.claude' }
    Join-Path $dir 'settings.json'
}
function Update-ClaudeStatus {
    $f = Get-ClaudeSettingsFile
    $connected = $false
    if (Test-Path $f) { try { $connected = ([string](([IO.File]::ReadAllText($f) | ConvertFrom-Json).statusLine.command) -match 'claude-statusline\.ps1') } catch { } }
    if ($connected) {
        $msg = 'Connected, but no Claude Code reply yet. Close all Claude Code windows, open it again and send any message.'
        $seenFile = Join-Path $Root 'output\claude_seen.json'
        if (Test-Path $seenFile) {
            try {
                $seen = [IO.File]::ReadAllText($seenFile) | ConvertFrom-Json
                $when = [DateTimeOffset]::FromUnixTimeSeconds([int64]$seen.at).LocalDateTime.ToString('MMM d, HH:mm')
                if ($seen.usage) { $msg = "Connected. Usage last received from Claude Code at $when." }
                else { $msg = "Connected, but Claude Code's last reply ($when, version $($seen.version)) had no usage numbers. Run 'claude update' and sign in with your Pro or Max plan (not an API key)." }
            } catch { }
        }
        $ui.ClaudeStatus.Text = $msg; $ui.ClaudeBtn.Content = 'Disconnect'
    }
    elseif (Test-Path (Split-Path $f)) { $ui.ClaudeStatus.Text = 'Not connected. Connect to show your real Claude plan usage (Pro, Max or Ultra).'; $ui.ClaudeBtn.Content = 'Connect' }
    else { $ui.ClaudeStatus.Text = 'Claude Code is not on this PC. Install it and sign in once, then click Connect.'; $ui.ClaudeBtn.Content = 'Connect' }
}
$ui.ClaudeBtn.Add_Click({
    try {
        $script_ = Join-Path $PSScriptRoot 'connect-claude.ps1'
        if ($ui.ClaudeBtn.Content -eq 'Disconnect') { $out = & $script_ -Disconnect 6>&1 | Out-String } else { $out = & $script_ 6>&1 | Out-String }
        Set-Status $out.Trim()
    } catch { Set-Status "Could not change the Claude Code connection: $($_.Exception.Message)" $true }
    Update-ClaudeStatus; Request-FreshPreview
})

$ghDat = Join-Path $Root 'github.dat'
function Update-GhStatus {
    $ui.GhPastePanel.Visibility = 'Collapsed'
    if (([string]$S.github_token).Trim()) { $ui.GhStatus.Text = 'Connected with the token in settings.txt.'; $ui.GhBtn.Content = 'Connect'; $ui.GhBtn.IsEnabled = $false; return }
    $ui.GhBtn.IsEnabled = $true
    if (Test-Path $ghDat) {
        $how = 'a saved token (encrypted for your Windows account)'
        if (([IO.File]::ReadAllText($ghDat)).Trim() -eq 'gh') { $how = 'the GitHub CLI' }
        $ui.GhStatus.Text = "Connected through $how. Shows review requests, notifications and your contribution streak."
        $ui.GhBtn.Content = 'Disconnect'
    } else { $ui.GhStatus.Text = 'Not connected.'; $ui.GhBtn.Content = 'Connect' }
}
function Invoke-GhConnect([string]$token) {
    $script_ = Join-Path $PSScriptRoot 'connect-github.ps1'
    if ($token) { $out = & $script_ -Root $Root -Token $token -NoGh 6>&1 | Out-String } else { $out = & $script_ -Root $Root 6>&1 | Out-String }
    Set-Status $out.Trim() (-not (Test-Path $ghDat))
    Update-GhStatus; Request-FreshPreview
}
$ui.GhBtn.Add_Click({
    try {
        if ($ui.GhBtn.Content -eq 'Disconnect') { & (Join-Path $PSScriptRoot 'connect-github.ps1') -Root $Root -Disconnect 6>&1 | Out-Null; Set-Status 'GitHub disconnected.'; Update-GhStatus; Request-FreshPreview; return }
        $ghOk = $false
        if (Get-Command gh -ErrorAction SilentlyContinue) { & gh auth token 2>$null | Out-Null; $ghOk = ($LASTEXITCODE -eq 0) }
        if ($ghOk) { Invoke-GhConnect ''; return }
        Start-Process 'https://github.com/settings/tokens/new?description=Lock%20Widgets&scopes=notifications,read:user,repo:status'
        $ui.GhPastePanel.Visibility = 'Visible'; $ui.GhToken.Focus() | Out-Null
    } catch { Set-Status "Could not connect GitHub: $($_.Exception.Message)" $true }
})
$ui.GhSave.Add_Click({
    try { $t = $ui.GhToken.Password.Trim(); $ui.GhToken.Clear(); if ($t) { Invoke-GhConnect $t } }
    catch { Set-Status "Could not connect GitHub: $($_.Exception.Message)" $true }
})
Update-ClaudeStatus
Update-GhStatus

# ---------- weather place (Open-Meteo geocoding, no account) ----------

function Find-City {
    $q = $ui.CityBox.Text.Trim()
    if (-not $q) { $script:weather = @{ city = ''; lat = ''; lon = '' }; $ui.CityResult.Text = 'Weather is off.'; return $true }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $r = Invoke-RestMethod ("https://geocoding-api.open-meteo.com/v1/search?count=1&language=en&format=json&name=" + [Uri]::EscapeDataString($q)) -TimeoutSec 15
    $hit = @($r.results)[0]
    if (-not $hit) { $ui.CityResult.Text = "Could not find ""$q"". Try the nearest big city."; return $false }
    $name = (@($hit.name, $hit.admin1, $hit.country) | Where-Object { $_ } | Select-Object -Unique) -join ', '
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $script:weather = @{ city = [string]$hit.name; lat = ([double]$hit.latitude).ToString('0.####', $inv); lon = ([double]$hit.longitude).ToString('0.####', $inv) }
    $ui.CityResult.Text = "Found $name"
    $true
}
$ui.CityFind.Add_Click({ try { if (Find-City) { Request-FreshPreview } } catch { $ui.CityResult.Text = "Could not look that up: $($_.Exception.Message)" } })
$ui.CityBox.Add_KeyDown({ if ($_.Key -eq 'Return') { try { if (Find-City) { Request-FreshPreview } } catch { $ui.CityResult.Text = "Could not look that up: $($_.Exception.Message)" } } })

# Windows location (Settings > Privacy & security > Location), rounded to about 1 km; the place name comes
# from BigDataCloud's free lookup (no account). Only the rounded position is sent.
function Find-MyLocation {
    $ui.CityResult.Text = 'Finding your location...'
    $win.Dispatcher.Invoke([action]{ }, 'Render')   # let the text show before the wait
    Add-Type -AssemblyName System.Device
    $w = New-Object System.Device.Location.GeoCoordinateWatcher
    try {
        [void]$w.TryStart($false, [TimeSpan]::FromSeconds(10))
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($w.Position.Location.IsUnknown -and $w.Permission -ne 'Denied' -and $sw.Elapsed.TotalSeconds -lt 10) { Start-Sleep -Milliseconds 200 }
        $loc = $w.Position.Location
        if ($w.Permission -eq 'Denied' -or $loc.IsUnknown) {
            $ui.CityResult.Text = 'Windows did not share your location. Turn on Settings > Privacy & security > Location (and "Let desktop apps access your location"), or type your city and click Find.'
            return $false
        }
        $inv = [Globalization.CultureInfo]::InvariantCulture
        $lat = ([Math]::Round($loc.Latitude, 2)).ToString('0.##', $inv); $lon = ([Math]::Round($loc.Longitude, 2)).ToString('0.##', $inv)
    } finally { $w.Dispose() }
    $name = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $r = Invoke-RestMethod "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=$lat&longitude=$lon&localityLanguage=en" -TimeoutSec 15
        $name = (@($r.city, $r.locality, $r.countryName) | Where-Object { $_ } | Select-Object -First 1)
        $full = (@($r.city, $r.principalSubdivision, $r.countryName) | Where-Object { $_ } | Select-Object -Unique) -join ', '
    } catch { }
    if (-not $name) { $name = "$lat, $lon"; $full = $name }
    $script:weather = @{ city = [string]$name; lat = $lat; lon = $lon }
    $ui.CityBox.Text = $name
    $ui.CityResult.Text = "Using your location: $full"
    $true
}
$ui.CityHere.Add_Click({ try { if (Find-MyLocation) { Request-FreshPreview } } catch { $ui.CityResult.Text = "Could not find your location: $($_.Exception.Message)" } })

# ---------- wallpaper ----------

$ui.WallBtn.Add_Click({
    $d = New-Object Microsoft.Win32.OpenFileDialog
    $d.Filter = 'Pictures|*.jpg;*.jpeg;*.png;*.bmp;*.webp'
    $d.InitialDirectory = [Environment]::GetFolderPath('MyPictures')
    if (-not $d.ShowDialog($win)) { return }
    try {
        $ext = [IO.Path]::GetExtension($d.FileName).ToLowerInvariant()
        $name = "wallpaper$ext"
        Copy-Item -LiteralPath $d.FileName -Destination (Join-Path $Root $name) -Force
        $script:wallpaper = $name
        Show-Wallpaper; Request-Preview
        Set-Status 'New picture chosen. Click Save and update to use it.'
    } catch { Set-Status "Could not copy that picture: $($_.Exception.Message)" $true }
})

# ---------- save ----------

# ---------- Todoist and Google Calendar (secrets saved encrypted for this Windows account) ----------
$tdDat = Join-Path $Root 'todoist.dat'; $calDat = Join-Path $Root 'calendar.dat'
function Clear-CalendarCache { Get-ChildItem (Join-Path $Root 'output') -Recurse -Filter 'calendar_next.json' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue }
function Update-TdStatus {
    if (Test-Path $tdDat) {
        $ui.TdStatus.Text = "Connected. Today's and overdue tasks come from Todoist, so tasks you add on your phone show here too."; $ui.TdBtn.Content = 'Disconnect'
        $ui.TasksNote.Text = 'Your tasks come from Todoist now. This list is kept for when you disconnect.'; $ui.TasksBox.IsEnabled = $false
    } else {
        $ui.TdStatus.Text = 'Not connected. Tasks come from the list in Tasks below.'; $ui.TdBtn.Content = 'Connect'
        $ui.TasksNote.Text = 'One task per line. Put [x] in front of a finished one; the pet is happy when you finish a task.'; $ui.TasksBox.IsEnabled = $true
    }
}
function Update-CalStatus {
    if (Test-Path $calDat) { $ui.CalStatus.Text = 'Connected. Your next meeting shows in the Next calendar event widget.'; $ui.CalBtn.Content = 'Disconnect' }
    else { $ui.CalStatus.Text = 'Not connected.'; $ui.CalBtn.Content = 'Connect' }
}
Update-TdStatus; Update-CalStatus

# Spotify: connect-spotify.ps1 signs in through the browser (up to 3 minutes), so it runs on its own and a timer waits for it
$spDat = Join-Path $Root 'spotify.dat'; $spResult = Join-Path $env:TEMP 'LockWidgets-spotify.txt'
function Update-SpStatus {
    if (Test-Path $spDat) { $ui.SpStatus.Text = 'Connected. The music widget shows the progress bar, time and cover for Spotify songs.'; $ui.SpBtn.Content = 'Disconnect' }
    else { $ui.SpStatus.Text = 'Not connected. Spotify songs show their name only (no progress bar or cover).'; $ui.SpBtn.Content = 'Connect' }
}
Update-SpStatus
$script:spProc = $null
$spTimer = New-Object Windows.Threading.DispatcherTimer; $spTimer.Interval = [TimeSpan]::FromSeconds(1)
$spTimer.Add_Tick({
    if (-not $script:spProc -or -not $script:spProc.HasExited) { return }
    $spTimer.Stop(); $script:spProc = $null; $ui.SpSignIn.IsEnabled = $true
    $msg = ''; if (Test-Path $spResult) { $msg = ([IO.File]::ReadAllText($spResult)).Trim() }
    if ($msg -eq 'ok' -and (Test-Path $spDat)) { $ui.SpPastePanel.Visibility = 'Collapsed'; Update-SpStatus; Request-FreshPreview }
    else { if (-not $msg) { $msg = 'the sign-in stopped' }; $ui.SpStatus.Text = "Not connected: $msg" }
})
$ui.SpBtn.Add_Click({
    if (Test-Path $spDat) { Remove-Item $spDat -Force; $ui.SpPastePanel.Visibility = 'Collapsed'; Update-SpStatus; Request-FreshPreview; return }
    Start-Process 'https://developer.spotify.com/dashboard'
    $ui.SpPastePanel.Visibility = 'Visible'; [void]$ui.SpClient.Focus()
})
$ui.SpSignIn.Add_Click({
    $id = $ui.SpClient.Text.Trim()
    if ($id -notmatch '^[0-9a-fA-F]{32}$') { $ui.SpStatus.Text = 'Paste the Client ID first: 32 letters and numbers, from your Spotify app''s page.'; return }
    Remove-Item $spResult -ErrorAction SilentlyContinue
    $script:spProc = Start-LwHidden @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'connect-spotify.ps1')`"", '-ClientId', $id, '-Root', "`"$Root`"")
    $ui.SpSignIn.IsEnabled = $false; $ui.SpStatus.Text = 'Spotify opened in your browser: click Agree there. Waiting...'
    $spTimer.Start()
})
$ui.TdBtn.Add_Click({
    if (Test-Path $tdDat) { Remove-Item $tdDat -Force; $ui.TdPastePanel.Visibility = 'Collapsed'; Update-TdStatus; Request-FreshPreview; return }
    Start-Process 'https://app.todoist.com/app/settings/integrations/developer'
    $ui.TdPastePanel.Visibility = 'Visible'; [void]$ui.TdToken.Focus()
})
$ui.TdSave.Add_Click({
    $t = $ui.TdToken.Password.Trim()
    if (-not $t) { $ui.TdStatus.Text = 'Paste the API token first.'; return }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        [void](Invoke-RestMethod 'https://api.todoist.com/api/v1/tasks/filter?limit=1&query=today' -Headers @{ Authorization = "Bearer $t" } -TimeoutSec 15)
    } catch { $ui.TdStatus.Text = "Todoist did not accept that token ($($_.Exception.Message)). Nothing was saved."; return }
    Protect-LwSecret $tdDat $t
    $ui.TdToken.Password = ''; $ui.TdPastePanel.Visibility = 'Collapsed'; Update-TdStatus; Request-FreshPreview
})
$ui.CalBtn.Add_Click({
    if (Test-Path $calDat) { Remove-Item $calDat -Force; Clear-CalendarCache; $ui.CalPastePanel.Visibility = 'Collapsed'; Update-CalStatus; Request-FreshPreview; return }
    Start-Process 'https://calendar.google.com/calendar/r/settings'
    $ui.CalPastePanel.Visibility = 'Visible'; [void]$ui.CalUrl.Focus()
})
$ui.CalSave.Add_Click({
    $u = $ui.CalUrl.Password.Trim() -replace '^webcals?://', 'https://'
    if ($u -notmatch '^https://\S+$') { $ui.CalStatus.Text = 'That is not a calendar address: it starts with https://. Nothing was saved.'; return }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $wc = New-Object Net.WebClient; $text = $wc.DownloadString($u); $wc.Dispose()
        if ($text -notmatch 'BEGIN:VCALENDAR') { throw 'it did not return a calendar' }
    } catch { $ui.CalStatus.Text = "Could not read that calendar ($($_.Exception.Message)). Nothing was saved."; return }
    Protect-LwSecret $calDat $u
    Clear-CalendarCache
    $ui.CalUrl.Password = ''; $ui.CalPastePanel.Visibility = 'Collapsed'; Update-CalStatus; Request-FreshPreview
})

# ---------- world clocks ----------
# City|Country|Windows time zone id|code. Only zones this PC knows are offered.
$script:cities = @(foreach ($line in @'
Honolulu|USA|Hawaiian Standard Time|HNL
Anchorage|USA|Alaskan Standard Time|ANC
Los Angeles|USA|Pacific Standard Time|LAX
San Francisco|USA|Pacific Standard Time|SFO
Seattle|USA|Pacific Standard Time|SEA
Vancouver|Canada|Pacific Standard Time|YVR
Denver|USA|Mountain Standard Time|DEN
Phoenix|USA|US Mountain Standard Time|PHX
Mexico City|Mexico|Central Standard Time (Mexico)|MEX
Chicago|USA|Central Standard Time|ORD
Dallas|USA|Central Standard Time|DFW
New York|USA|Eastern Standard Time|JFK
Toronto|Canada|Eastern Standard Time|YYZ
Miami|USA|Eastern Standard Time|MIA
Bogota|Colombia|SA Pacific Standard Time|BOG
Lima|Peru|SA Pacific Standard Time|LIM
Santiago|Chile|Pacific SA Standard Time|SCL
Buenos Aires|Argentina|Argentina Standard Time|EZE
Sao Paulo|Brazil|E. South America Standard Time|GRU
Reykjavik|Iceland|Greenwich Standard Time|KEF
London|United Kingdom|GMT Standard Time|LHR
Dublin|Ireland|GMT Standard Time|DUB
Lisbon|Portugal|GMT Standard Time|LIS
Paris|France|Romance Standard Time|CDG
Madrid|Spain|Romance Standard Time|MAD
Brussels|Belgium|Romance Standard Time|BRU
Amsterdam|Netherlands|W. Europe Standard Time|AMS
Berlin|Germany|W. Europe Standard Time|BER
Rome|Italy|W. Europe Standard Time|FCO
Zurich|Switzerland|W. Europe Standard Time|ZRH
Stockholm|Sweden|W. Europe Standard Time|ARN
Warsaw|Poland|Central European Standard Time|WAW
Prague|Czechia|Central Europe Standard Time|PRG
Athens|Greece|GTB Standard Time|ATH
Helsinki|Finland|FLE Standard Time|HEL
Kyiv|Ukraine|FLE Standard Time|KBP
Istanbul|Turkey|Turkey Standard Time|IST
Cairo|Egypt|Egypt Standard Time|CAI
Johannesburg|South Africa|South Africa Standard Time|JNB
Lagos|Nigeria|W. Central Africa Standard Time|LOS
Nairobi|Kenya|E. Africa Standard Time|NBO
Moscow|Russia|Russian Standard Time|SVO
Riyadh|Saudi Arabia|Arab Standard Time|RUH
Tel Aviv|Israel|Israel Standard Time|TLV
Tehran|Iran|Iran Standard Time|IKA
Dubai|United Arab Emirates|Arabian Standard Time|DXB
Karachi|Pakistan|Pakistan Standard Time|KHI
Mumbai|India|India Standard Time|BOM
New Delhi|India|India Standard Time|DEL
Bengaluru|India|India Standard Time|BLR
Kathmandu|Nepal|Nepal Standard Time|KTM
Dhaka|Bangladesh|Bangladesh Standard Time|DAC
Bangkok|Thailand|SE Asia Standard Time|BKK
Jakarta|Indonesia|SE Asia Standard Time|CGK
Ho Chi Minh City|Vietnam|SE Asia Standard Time|SGN
Singapore|Singapore|Singapore Standard Time|SIN
Kuala Lumpur|Malaysia|Singapore Standard Time|KUL
Manila|Philippines|Singapore Standard Time|MNL
Hong Kong|China|China Standard Time|HKG
Shanghai|China|China Standard Time|PVG
Beijing|China|China Standard Time|PEK
Taipei|Taiwan|Taipei Standard Time|TPE
Perth|Australia|W. Australia Standard Time|PER
Seoul|South Korea|Korea Standard Time|ICN
Tokyo|Japan|Tokyo Standard Time|HND
Adelaide|Australia|Cen. Australia Standard Time|ADL
Brisbane|Australia|E. Australia Standard Time|BNE
Sydney|Australia|AUS Eastern Standard Time|SYD
Melbourne|Australia|AUS Eastern Standard Time|MEL
Auckland|New Zealand|New Zealand Standard Time|AKL
UTC|Coordinated Universal Time|UTC|UTC
'@ -split "`r?`n") {
    $f = $line -split '\|'
    if ($f.Count -lt 4) { continue }
    try { [void][TimeZoneInfo]::FindSystemTimeZoneById($f[2]) } catch { continue }
    [pscustomobject]@{ name = $f[0]; country = $f[1]; tz = $f[2]; code = $f[3]; label = "$($f[0]), $($f[1])" }
})
$script:cities = @($script:cities | Sort-Object name)
foreach ($c in $script:cities) { [void]$ui.ClockPick.Items.Add($c.label) }
[void]$ui.HomeCity.Items.Add('(none)')
foreach ($c in $script:cities) { [void]$ui.HomeCity.Items.Add($c.label) }

# a typed or picked text -> city: exact label, then city name, then the first city or country starting with it
function Find-ClockCity([string]$text) {
    $t = $text.Trim(); if (-not $t) { return $null }
    foreach ($test in { $_.label -eq $t }, { $_.name -eq $t }, { $_.name -like "$t*" }, { $_.country -like "$t*" }) {
        $hit = @($script:cities | Where-Object $test)
        if ($hit.Count) { return $hit[0] }
    }
    $null
}

# the chosen clocks: name, Windows zone, code (custom ones typed into settings.txt are kept as they are)
$script:clocks = New-Object Collections.ArrayList
foreach ($e in (([string]$S.world_clocks) -split ',')) {
    $f = $e -split '\|'
    if ($f.Count -ge 2 -and $f[0].Trim()) { $code = ''; if ($f.Count -gt 2) { $code = $f[2].Trim() }; [void]$script:clocks.Add([pscustomobject]@{ name = $f[0].Trim(); tz = $f[1].Trim(); code = $code }) }
}
function Show-Clocks([int]$select = -1) {
    $ui.ClockList.Items.Clear()
    foreach ($k in $script:clocks) {
        $label = $k.name; $hit = @($script:cities | Where-Object { $_.name -eq $k.name -and $_.tz -eq $k.tz })
        if ($hit.Count) { $label = $hit[0].label }
        [void]$ui.ClockList.Items.Add($label)
    }
    if ($select -ge 0 -and $select -lt $script:clocks.Count) { $ui.ClockList.SelectedIndex = $select }
}
Show-Clocks
$hc = ([string]$S.home_clock) -split '\|'
if ($hc[0].Trim()) { $hit = Find-ClockCity $hc[0]; if ($hit -and $hit.name -eq $hc[0].Trim()) { $ui.HomeCity.SelectedItem = $hit.label } else { $ui.HomeCity.Text = $hc[0].Trim() } }
else { $ui.HomeCity.SelectedIndex = 0 }
$script:homeCode = ''; if ($hc.Count -gt 1) { $script:homeCode = $hc[1].Trim() }

$ui.ClockAdd.Add_Click({
    $c = Find-ClockCity $ui.ClockPick.Text
    if (-not $c) { $ui.ClockNote.Text = 'Pick a city from the list (type a city or country to search).'; return }
    if (@($script:clocks | Where-Object { $_.name -eq $c.name -and $_.tz -eq $c.tz }).Count) { $ui.ClockNote.Text = "$($c.name) is already on the list."; return }
    [void]$script:clocks.Add([pscustomobject]@{ name = $c.name; tz = $c.tz; code = $c.code })
    $ui.ClockNote.Text = ''; $ui.ClockPick.Text = ''
    Show-Clocks ($script:clocks.Count - 1); Request-Preview
})
$ui.ClockRemove.Add_Click({
    $i = $ui.ClockList.SelectedIndex; if ($i -lt 0) { return }
    $script:clocks.RemoveAt($i); Show-Clocks ([Math]::Min($i, $script:clocks.Count - 1)); Request-Preview
})
foreach ($b in @(@($ui.ClockUp, -1), @($ui.ClockDown, 1))) {
    $b[0].Tag = $b[1]
    $b[0].Add_Click({
        param($sender)
        $i = $ui.ClockList.SelectedIndex; $j = $i + [int]$sender.Tag
        if ($i -lt 0 -or $j -lt 0 -or $j -ge $script:clocks.Count) { return }
        $x = $script:clocks[$i]; $script:clocks[$i] = $script:clocks[$j]; $script:clocks[$j] = $x
        Show-Clocks $j; Request-Preview
    })
}
$ui.HomeCity.Add_SelectionChanged({ Request-Preview })
$ui.HomeCity.Add_LostFocus({ Request-Preview })

# What the window shows, as settings. Throws a plain message when something typed is not valid.
# $lookup: look the city up if it was edited (Save does; the preview uses the last found place).
function Get-Changes([bool]$lookup) {
    $c = [ordered]@{}
    Save-Layout
    $lk = $script:layouts.lock; $hm = $script:layouts.home
    $c.theme = @('pills', 'terminal')[$lk.theme]
    $c.home_theme = @('pills', 'terminal')[$hm.theme]
    $c.music_style = @('pill', 'card')[$ui.MusicBox.SelectedIndex]
    $c.lock_live = @('off', '3', '5', '7')[$ui.LockLiveBox.SelectedIndex]
    $c.widget_size = @('auto', '100', '115', '130')[$ui.SizeBox.SelectedIndex]
    $c.desktop = @('no', 'yes')[[int][bool]$ui.DeskOn.IsChecked]
    $c.desktop_pet = @('no', 'yes')[[int][bool]$ui.DeskPet.IsChecked]
    if ($ui.OllamaBox.SelectedIndex -ge 0) { $c.ollama_model = $script:ollamaModels[$ui.OllamaBox.SelectedIndex] }
    if ($ui.PetBox.SelectedIndex -ge 0 -and $script:pets.Count) { $c.pet = $script:pets[$ui.PetBox.SelectedIndex].id }
    $c.notif_apps = (@($script:notifBoxes | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Content }) -join ', ')
    foreach ($pair in @(@('show', '_place', $lk), @('home_show', '_home_place', $hm))) {
        $l = $pair[2]
        $on = @($rows.Keys | Where-Object { $l.on[$_] })
        if ($on.Count -eq $rows.Count) { $c[$pair[0]] = 'all' } elseif ($on.Count) { $c[$pair[0]] = $on -join ', ' } else { $c[$pair[0]] = 'none' }
        foreach ($k in $rows.Keys) { if ($rows[$k].combo) { $c["$k$($pair[1])"] = $spotKeys[$l.spot[$k]] } }
    }

    foreach ($g in @(@('grok_day', $ui.GrokDay), @('grok_month', $ui.GrokMonth))) {
        $t = $g[1].Text.Trim().TrimEnd('%')
        if ($t -ne '' -and $null -eq (Get-SettingPct $t)) { throw "Grok usage must be a number from 0 to 100 (or blank)." }
        $c[$g[0]] = $t
    }
    $repo = $ui.GhRepo.Text.Trim()
    if ($repo -match '^https?://github\.com/') { $repo = ($repo -replace '^https?://github\.com/', '' -replace '(\.git)?/?$', '') }
    if ($repo -ne '' -and $repo -notmatch '^[\w.-]+/[\w.-]+$') { throw 'The repository must look like owner/name.' }
    $c.github_repo = $repo

    if ($lookup -and $ui.CityBox.Text.Trim() -ne $script:weather.city) { if (-not (Find-City)) { throw $ui.CityResult.Text } }
    $c.weather_city = $script:weather.city; $c.weather_lat = $script:weather.lat; $c.weather_lon = $script:weather.lon
    if ($script:wallpaper) { $c.wallpaper = $script:wallpaper }

    $c.world_clocks = (@($script:clocks | ForEach-Object { (@($_.name, $_.tz, $_.code) | Where-Object { $_ }) -join '|' }) -join ', ')
    $ht = [string]$ui.HomeCity.Text
    if ($ui.HomeCity.SelectedItem -eq '(none)' -or -not $ht.Trim() -or $ht -eq '(none)') { $c.home_clock = '' }
    else {
        $hit = @($script:cities | Where-Object { $_.label -eq $ht.Trim() -or $_.name -eq $ht.Trim() })
        if ($hit.Count) { $c.home_clock = "$($hit[0].name)|$($hit[0].code)" }
        else { $c.home_clock = ($ht.Trim() -replace '[|,]', ' ') + $(if ($script:homeCode) { "|$script:homeCode" } else { '' }) }
    }
    $c
}
function Get-TasksText { ($ui.TasksBox.Text -replace "`r`n", "`n" -replace "`n", "`r`n").TrimEnd() + "`r`n" }

function Save-All {
    $c = Get-Changes $true
    Save-Settings $settingsPath $c
    [IO.File]::WriteAllText($tasksPath, (Get-TasksText), $Utf8)
    # the desktop app reads settings.txt itself; start it if it is wanted and not running (it allows one copy)
    if (-not $SelfTest -and ($c.desktop -eq 'yes' -or $c.desktop_pet -eq 'yes')) { Start-Process wscript.exe -ArgumentList "`"$(Join-Path $PSScriptRoot 'run-desktop.vbs')`"" }
}

# ---------- live preview: a draft copy of the settings, drawn by preview.ps1 (never sets the lock screen) ----------

$previewDir = Join-Path $env:TEMP 'LockWidgets-preview'
$draftSettings = Join-Path $previewDir 'settings.txt'
$draftTasks = Join-Path $previewDir 'tasks.txt'
$script:pproc = $null; $script:pending = $false; $script:needFresh = $true; $script:dataKey = $null

function Start-Preview {
    if ($script:pproc -and -not $script:pproc.HasExited) { $script:pending = $true; return }
    try { $c = Get-Changes $false } catch { Set-Status $_.Exception.Message $true; return }
    $tasks = Get-TasksText
    # data the cached preview cannot reuse: typed numbers, repo, place, tasks
    $key = "$($c.grok_day)|$($c.grok_month)|$($c.github_repo)|$($c.weather_lat)|$($c.weather_lon)|$($c.world_clocks)|$($c.home_clock)|$tasks"
    if ($key -ne $script:dataKey) { $script:needFresh = $true; $script:dataKey = $key }
    New-Item -ItemType Directory -Force $previewDir | Out-Null
    if (Test-Path $settingsPath) { Copy-Item $settingsPath $draftSettings -Force } else { [IO.File]::WriteAllText($draftSettings, '', $Utf8) }
    Save-Settings $draftSettings $c
    if ($script:screen -eq 'home') {
        # draw the home layout: its theme, list and spots stand in for the lock screen's in the draft
        $hs = Get-HomeSettings (Read-Settings $draftSettings)
        $o = [ordered]@{ theme = $hs.theme; show = $hs.show }
        foreach ($k in $script:HomePlaceDefaults.Keys) { $o["$($k)_place"] = $hs["$($k)_place"] }
        # behind it, the real desktop picture (the undimmed one: the Terminal look dims it itself)
        $wall = [string](Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name WallPaper -ErrorAction SilentlyContinue).WallPaper
        $orig = Join-Path $Root 'output\desktop\wallpaper_original.txt'
        if ($wall -like '*home_dim.jpg' -and (Test-Path -LiteralPath $orig)) { $wall = ([IO.File]::ReadAllText($orig)).Trim() }
        if ($wall -and (Test-Path -LiteralPath $wall)) { $o.wallpaper = $wall }
        Save-Settings $draftSettings $o
    }
    [IO.File]::WriteAllText($draftTasks, $tasks, $Utf8)
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'preview.ps1')`"", '-Root', "`"$Root`"",
        '-SettingsPath', "`"$draftSettings`"", '-OutDir', "`"$previewDir`"", '-TasksPath', "`"$draftTasks`"")
    if ($script:needFresh) { $a += '-Fresh'; $script:needFresh = $false }
    $script:pstart = (Get-Date).AddSeconds(-1)
    $script:pproc = Start-LwHidden $a
    $ui.PreviewLabel.Text = 'Preview - updating...'
    $pollPreview.Start()
}
$pollPreview = New-Object Windows.Threading.DispatcherTimer
$pollPreview.Interval = [TimeSpan]::FromMilliseconds(250)
$pollPreview.Add_Tick({
    if (-not $script:pproc.HasExited) { return }
    $pollPreview.Stop()
    $png = Get-ChildItem $previewDir -Filter 'lock_*.png' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
    if ($png -and $png.LastWriteTime -ge $script:pstart) {
        $ui.Preview.Source = Get-Bitmap $png.FullName 1400; $ui.PreviewNote.Visibility = 'Collapsed'
        if ($script:screen -eq 'home') { $ui.PreviewLabel.Text = 'Your home screen (desktop widgets; your desktop picture shows behind them)' }
        else { $ui.PreviewLabel.Text = 'Preview (not saved yet: click Save to put it on your lock screen)' }
    } else { $ui.PreviewLabel.Text = 'Preview - could not draw it; see the status below' }
    if ($script:pending) { $script:pending = $false; Start-Preview }
})
$debounce = New-Object Windows.Threading.DispatcherTimer
$debounce.Interval = [TimeSpan]::FromMilliseconds(600)
$debounce.Add_Tick({ $debounce.Stop(); Start-Preview })
function Request-Preview { if ($script:loading) { return }; $debounce.Stop(); $debounce.Start() }
function Request-FreshPreview { $script:needFresh = $true; Request-Preview }

$ui.ThemeBox.Add_SelectionChanged({ Request-Preview })
$ui.MusicBox.Add_SelectionChanged({ Request-Preview })
$ui.SizeBox.Add_SelectionChanged({ Request-Preview })
foreach ($v in $rows.Values) {
    $v.cb.Add_Checked({ Request-Preview }); $v.cb.Add_Unchecked({ Request-Preview })
    if ($v.combo) { $v.combo.Add_SelectionChanged({ Request-Preview }) }
}
foreach ($tb in $ui.GrokDay, $ui.GrokMonth, $ui.GhRepo, $ui.TasksBox) { $tb.Add_TextChanged({ Request-Preview }) }

$script:proc = $null
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(500)
$timer.Add_Tick({
    if (-not $script:proc.HasExited) { return }
    $timer.Stop(); $ui.SaveBtn.IsEnabled = $true
    if ($script:screen -eq 'home') {
        # the desktop widgets read settings.txt within 5 seconds; show the home layout, not the lock screen picture
        Set-Status 'Saved. Your home screen updates in a few seconds (the lock screen is updated too).'
        Start-Preview; return
    }
    $png = Show-LatestLockScreen
    if ($script:proc.ExitCode -eq 0 -and $png -and $png.LastWriteTime -ge $script:started) { Set-Status 'Saved. Your lock screen is updated; press Windows + L to see it.'; $ui.PreviewLabel.Text = 'Your lock screen (saved)' }
    else {
        $log = Join-Path $Root 'logs\update.log'
        $last = ''; if (Test-Path $log) { $last = (Get-Content $log -Tail 1) }
        Set-Status "Saved, but the lock screen did not update. $last" $true
    }
})

$ui.SaveBtn.Add_Click({
    try { Save-All } catch { Set-Status $_.Exception.Message $true; return }
    $ui.SaveBtn.IsEnabled = $false
    Set-Status 'Saved. Drawing your lock screen...'
    $script:started = (Get-Date).AddSeconds(-1)
    $script:proc = Start-LwHidden @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $PSScriptRoot 'update.ps1')`"")
    $timer.Start()
})
$ui.FolderBtn.Add_Click({ Start-Process explorer.exe $Root })

[void](Show-LatestLockScreen)
# Once the window is up: find the weather place if there is none yet, then draw the first preview
$win.Add_ContentRendered({
    if ($SelfTest) { return }
    if (-not $script:weather.lat) { try { [void](Find-MyLocation) } catch { } }
    Start-Preview
})

if ($SelfTest) {
    # Off screen: render a picture of the window, then save with a few changes
    $win.WindowStartupLocation = 'Manual'; $win.Left = -3000; $win.Top = 0; $win.ShowActivated = $false; $win.ShowInTaskbar = $false
    $win.Show(); $win.UpdateLayout()
    if ($Shot) {
        # second picture scrolled to the bottom: <name>-2.png
        foreach ($i in 1, 2) {
            if ($i -eq 2) { $win.Content.Children[0].ScrollToEnd(); $win.UpdateLayout() }
            $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$win.ActualWidth), ([int]$win.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
            $bmp.Render($win.Content)
            $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
            $path = $Shot; if ($i -eq 2) { $path = $Shot -replace '\.png$', '-2.png' }
            $fs = [IO.File]::Create($path); try { $enc.Save($fs) } finally { $fs.Dispose() }
        }
    }
    $ui.ThemeBox.SelectedIndex = 1
    $ui.MusicBox.SelectedIndex = 1
    $rows['codex'].cb.IsChecked = $false
    $rows['github'].combo.SelectedIndex = [array]::IndexOf($spotKeys, 'middle-right')
    $ui.PetBox.SelectedIndex = [array]::IndexOf(@($script:pets | ForEach-Object { $_.id }), 'kitsu')
    foreach ($cb in $script:notifBoxes) { if ([string]$cb.Content -eq 'Slack') { $cb.IsChecked = $false } }
    $ui.GrokDay.Text = '33'
    $ui.GhRepo.Text = 'https://github.com/octo/hello.git'
    $ui.TasksBox.Text = "[x] One`r`nTwo"
    # world clocks: add Seoul by typing part of the country, drop the first clock, pick a home city
    $ui.ClockPick.Text = 'South Kor'; $ui.ClockAdd.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent)))
    $ui.ClockList.SelectedIndex = 0; $ui.ClockRemove.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent)))
    $ui.HomeCity.SelectedItem = 'Tokyo, Japan'
    # home screen: its own theme, list and spot; the lock screen keeps its own
    $ui.ScrHome.IsChecked = $true
    $ui.ThemeBox.SelectedIndex = 1
    $ui.LayoutWhole.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent)))
    $rows['tasks'].cb.IsChecked = $false
    $rows['github'].combo.SelectedIndex = [array]::IndexOf($spotKeys, 'top-right')
    Save-All
    $win.Close()
    return
}
[void]$win.ShowDialog()
