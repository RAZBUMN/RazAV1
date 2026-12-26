# RazAV1 - the window
# Dot-sourced by av1_helper.ps1, which holds the script parameters every part reads.

# ---------------------------------------------------------------------------------------------
# gui   (WPF window: queue, per-file settings, profiles, start, progress, approval)
# ---------------------------------------------------------------------------------------------
$WfNames = @(
    '1. 1080p Movie',
    '2. 1080p TV Episode',
    '3. 4K SDR to 1080p  [Lanczos downscale]',
    '4. 4K HDR / Dolby Vision to 1080p SDR  [Hable tonemap]',
    '5. Anime  [no denoise, 10 s keyint, VB 1]',
    '6. 4K SDR to 4K SDR  [native resolution]',
    '7. 4K HDR to 4K HDR10  [HDR10 kept, DV layer dropped]'
)
$WfShort = @('', '1080p Movie', '1080p TV', '4K to 1080p', '4K HDR to SDR', 'Anime', '4K SDR', '4K HDR10')
$GrainStatic = @('None  [digital clean, no grain table]', 'ISO 200  [clean digital sensor noise]', 'ISO 400  [standard 35mm]', 'ISO 800  [gritty 16mm, high noise]')
$GrainAdaptive = @('Light  [modern digital]', 'Medium  [typical 35mm]', 'Heavy  [16mm or old film]')
$CpuValues = @('max', 'normal', 'low')
$CpuNames = @('Max  [AboveNormal, EcoQoS off, all cores]', 'Normal  [EcoQoS off]', 'Low  [BelowNormal, PC stays smooth]')
$DoneValues = @('none', 'sleep', 'shutdown')
$DoneNames = @('Nothing', 'Sleep', 'Shut down')

$script:GuiPump = $false

$GuiResources = @'
<SolidColorBrush x:Key="BrBg" Color="#000000"/>
<SolidColorBrush x:Key="BrCard" Color="#0B0D10"/>
<SolidColorBrush x:Key="BrField" Color="#14171C"/>
<SolidColorBrush x:Key="BrLine" Color="#232830"/>
<SolidColorBrush x:Key="BrFg" Color="#D6DAE1"/>
<SolidColorBrush x:Key="BrDim" Color="#8A919C"/>
<SolidColorBrush x:Key="BrAccent" Color="#1F5FBF"/>
<SolidColorBrush x:Key="BrAccentHi" Color="#2B74E0"/>
<SolidColorBrush x:Key="BrAccentText" Color="#5B9BF0"/>
<SolidColorBrush x:Key="BrLog" Color="#050607"/>
<SolidColorBrush x:Key="BrHover" Color="#1A1F27"/>
<SolidColorBrush x:Key="BrSelect" Color="#12284A"/>
<Style x:Key="Card" TargetType="Border">
  <Setter Property="Background" Value="{StaticResource BrCard}"/>
  <Setter Property="BorderBrush" Value="{StaticResource BrLine}"/>
  <Setter Property="BorderThickness" Value="1"/>
  <Setter Property="CornerRadius" Value="10"/>
  <Setter Property="Padding" Value="12"/>
</Style>
<Style x:Key="Head" TargetType="TextBlock">
  <Setter Property="FontSize" Value="11"/>
  <Setter Property="FontWeight" Value="SemiBold"/>
  <Setter Property="Foreground" Value="{StaticResource BrDim}"/>
  <Setter Property="Margin" Value="0,10,0,4"/>
  <Setter Property="TextWrapping" Value="Wrap"/>
</Style>
<Style TargetType="Button">
  <Setter Property="Foreground" Value="{StaticResource BrFg}"/>
  <Setter Property="Background" Value="{StaticResource BrField}"/>
  <Setter Property="BorderBrush" Value="{StaticResource BrLine}"/>
  <Setter Property="Padding" Value="11,5"/>
  <Setter Property="Margin" Value="0,0,8,0"/>
  <Setter Property="Cursor" Value="Hand"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="Button">
        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BrAccentHi}"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Opacity" Value="0.8"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.55"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style x:Key="AccentButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
  <Setter Property="Background" Value="{StaticResource BrAccent}"/>
  <Setter Property="BorderBrush" Value="{StaticResource BrAccent}"/>
  <Setter Property="Foreground" Value="#E8EEF8"/>
  <Setter Property="FontWeight" Value="SemiBold"/>
  <Style.Triggers>
    <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="{StaticResource BrAccentHi}"/></Trigger>
  </Style.Triggers>
</Style>
<Style x:Key="DangerButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
  <Setter Property="Foreground" Value="#E8A0A0"/>
  <Setter Property="BorderBrush" Value="#4A2228"/>
</Style>
<Style x:Key="Stat" TargetType="TextBlock">
  <Setter Property="FontSize" Value="18"/>
  <Setter Property="FontWeight" Value="SemiBold"/>
  <Setter Property="Foreground" Value="#D6DAE1"/>
</Style>
<Style x:Key="StatLabel" TargetType="TextBlock">
  <Setter Property="FontSize" Value="10.5"/>
  <Setter Property="FontWeight" Value="SemiBold"/>
  <Setter Property="Foreground" Value="#6E7580"/>
  <Setter Property="Margin" Value="0,0,0,2"/>
</Style>
<Style x:Key="StatSub" TargetType="TextBlock">
  <Setter Property="FontSize" Value="11"/>
  <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
  <Setter Property="Foreground" Value="#8A919C"/>
  <Setter Property="Margin" Value="0,1,0,0"/>
</Style>
<Style x:Key="Tile" TargetType="Border">
  <Setter Property="Background" Value="#07080A"/>
  <Setter Property="BorderBrush" Value="#1A1E25"/>
  <Setter Property="BorderThickness" Value="1"/>
  <Setter Property="CornerRadius" Value="8"/>
  <Setter Property="Padding" Value="10,6"/>
  <Setter Property="Margin" Value="0,0,8,8"/>
  <Setter Property="MinWidth" Value="0"/>
</Style>
<Style TargetType="TextBox">
  <Setter Property="Background" Value="{StaticResource BrField}"/>
  <Setter Property="Foreground" Value="{StaticResource BrFg}"/>
  <Setter Property="BorderBrush" Value="{StaticResource BrLine}"/>
  <Setter Property="BorderThickness" Value="1"/>
  <Setter Property="CaretBrush" Value="{StaticResource BrFg}"/>
  <Setter Property="SelectionBrush" Value="{StaticResource BrAccent}"/>
  <Setter Property="Padding" Value="6,5"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="TextBox">
        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="5" SnapsToDevicePixels="True">
          <ScrollViewer x:Name="PART_ContentHost" Focusable="False"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.5"/></Trigger>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BrAccentHi}"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BrAccent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="ComboBoxItem">
  <Setter Property="Foreground" Value="{StaticResource BrFg}"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="ComboBoxItem">
        <Border x:Name="Bd" Background="Transparent" Padding="10,6">
          <ContentPresenter/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Bd" Property="Background" Value="{StaticResource BrHover}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Foreground" Value="{StaticResource BrDim}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="ComboBox">
  <Setter Property="Foreground" Value="{StaticResource BrFg}"/>
  <Setter Property="MinHeight" Value="28"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="ComboBox">
        <Grid>
          <ToggleButton Focusable="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
            <ToggleButton.Template>
              <ControlTemplate TargetType="ToggleButton">
                <Border x:Name="Bd" Background="{StaticResource BrField}" BorderBrush="{StaticResource BrLine}" BorderThickness="1" CornerRadius="6">
                  <Path HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0" Data="M0,0 L4,4 L8,0" Stroke="{StaticResource BrDim}" StrokeThickness="1.6"/>
                </Border>
                <ControlTemplate.Triggers>
                  <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="{StaticResource BrAccentHi}"/></Trigger>
                </ControlTemplate.Triggers>
              </ControlTemplate>
            </ToggleButton.Template>
          </ToggleButton>
          <ContentPresenter IsHitTestVisible="False" Margin="10,5,30,5" VerticalAlignment="Center" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}">
            <ContentPresenter.Resources><Style TargetType="TextBlock"><Setter Property="TextTrimming" Value="CharacterEllipsis"/></Style></ContentPresenter.Resources>
          </ContentPresenter>
          <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
            <Border Background="{StaticResource BrField}" BorderBrush="{StaticResource BrLine}" BorderThickness="1" CornerRadius="6" MaxHeight="320" MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}">
              <ScrollViewer VerticalScrollBarVisibility="Auto">
                <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/>
              </ScrollViewer>
            </Border>
          </Popup>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="GridViewColumnHeader">
  <Setter Property="Foreground" Value="{StaticResource BrDim}"/>
  <Setter Property="FontSize" Value="11"/>
  <Setter Property="FontWeight" Value="SemiBold"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="GridViewColumnHeader">
        <Grid>
          <Border Background="{StaticResource BrCard}" BorderBrush="{StaticResource BrLine}" BorderThickness="0,0,0,1" Padding="6,6">
            <ContentPresenter HorizontalAlignment="Left"/>
          </Border>
          <Thumb x:Name="PART_HeaderGripper" HorizontalAlignment="Right" Width="9" Margin="0,0,-5,0" Cursor="SizeWE" ToolTip="Drag to resize the column">
            <Thumb.Template>
              <ControlTemplate TargetType="Thumb">
                <Border Background="Transparent"><Rectangle Width="1" Margin="0,5" Fill="#232830" HorizontalAlignment="Center"/></Border>
              </ControlTemplate>
            </Thumb.Template>
          </Thumb>
        </Grid>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="ListViewItem">
  <Setter Property="Foreground" Value="{StaticResource BrFg}"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="ListViewItem">
        <Border x:Name="Bd" Background="Transparent" BorderBrush="{StaticResource BrLine}" BorderThickness="0,0,0,1" Padding="0,7">
          <GridViewRowPresenter Columns="{TemplateBinding GridView.ColumnCollection}" Content="{TemplateBinding Content}" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="{StaticResource BrHover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="Bd" Property="Background" Value="{StaticResource BrSelect}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="ListBox">
  <Setter Property="Background" Value="{StaticResource BrField}"/>
  <Setter Property="BorderBrush" Value="{StaticResource BrLine}"/>
  <Setter Property="BorderThickness" Value="1"/>
  <Setter Property="Foreground" Value="{StaticResource BrFg}"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="ListBox">
        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="1">
          <ScrollViewer Focusable="False" Padding="{TemplateBinding Padding}"><ItemsPresenter/></ScrollViewer>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="ListView">
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="ListView">
        <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
          <ScrollViewer Style="{DynamicResource {x:Static GridView.GridViewScrollViewerStyleKey}}" Focusable="False"><ItemsPresenter/></ScrollViewer>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.55"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="CheckBox">
  <Setter Property="Foreground" Value="{StaticResource BrFg}"/>
  <Setter Property="ContentTemplate">
    <Setter.Value>
      <DataTemplate><TextBlock Text="{Binding}" TextWrapping="Wrap"/></DataTemplate>
    </Setter.Value>
  </Setter>
  <Style.Triggers>
    <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
  </Style.Triggers>
</Style>
<Style TargetType="TabControl">
  <Setter Property="Background" Value="Transparent"/>
  <Setter Property="BorderThickness" Value="0"/>
  <Setter Property="Padding" Value="0"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="TabControl">
        <DockPanel>
          <Border DockPanel.Dock="Top" BorderBrush="#232830" BorderThickness="0,0,0,1" Margin="0,0,0,10">
            <WrapPanel IsItemsHost="True"/>
          </Border>
          <ContentPresenter ContentSource="SelectedContent"/>
        </DockPanel>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="TabItem">
  <Setter Property="Foreground" Value="#8A919C"/>
  <Setter Property="FontWeight" Value="SemiBold"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="TabItem">
        <Border x:Name="bd" Padding="10,7" Margin="0,0,2,-1" BorderThickness="0,0,0,2" BorderBrush="Transparent" Background="Transparent" Cursor="Hand">
          <ContentPresenter ContentSource="Header" RecognizesAccessKey="False"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True">
            <Setter Property="Foreground" Value="#D6DAE1"/>
          </Trigger>
          <Trigger Property="IsSelected" Value="True">
            <Setter TargetName="bd" Property="BorderBrush" Value="#2B74E0"/>
            <Setter Property="Foreground" Value="#E8EEF8"/>
          </Trigger>
          <Trigger Property="IsEnabled" Value="False">
            <Setter Property="Opacity" Value="0.45"/>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="ListBoxItem">
  <Setter Property="Foreground" Value="{StaticResource BrFg}"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="Bd" Background="Transparent" Padding="8,5">
          <ContentPresenter/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="{StaticResource BrHover}"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="Bd" Property="Background" Value="{StaticResource BrSelect}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style x:Key="SbThumb" TargetType="Thumb">
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="Thumb">
        <Border x:Name="Bd" Background="#3A414C" CornerRadius="4" Margin="2" MinHeight="20" MinWidth="20"/>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#555E6B"/></Trigger>
          <Trigger Property="IsDragging" Value="True"><Setter TargetName="Bd" Property="Background" Value="{StaticResource BrAccent}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style x:Key="SbPage" TargetType="RepeatButton">
  <Setter Property="Focusable" Value="False"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="ScrollBar">
  <Setter Property="Background" Value="Transparent"/>
  <Setter Property="Width" Value="11"/>
  <Setter Property="MinWidth" Value="11"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="ScrollBar">
        <Track x:Name="PART_Track" IsDirectionReversed="True">
          <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource SbPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
          <Track.Thumb><Thumb Style="{StaticResource SbThumb}"/></Track.Thumb>
          <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource SbPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
        </Track>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
  <Style.Triggers>
    <Trigger Property="Orientation" Value="Horizontal">
      <Setter Property="Width" Value="Auto"/>
      <Setter Property="MinWidth" Value="0"/>
      <Setter Property="Height" Value="11"/>
      <Setter Property="MinHeight" Value="11"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="False">
              <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource SbPage}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
              <Track.Thumb><Thumb Style="{StaticResource SbThumb}"/></Track.Thumb>
              <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource SbPage}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Trigger>
  </Style.Triggers>
</Style>
<Style TargetType="ToolTip">
  <Setter Property="Background" Value="#0B0D10"/>
  <Setter Property="Foreground" Value="#D6DAE1"/>
  <Setter Property="BorderBrush" Value="#232830"/>
  <Setter Property="Padding" Value="9,6"/>
  <Setter Property="ContentTemplate">
    <Setter.Value>
      <DataTemplate><TextBlock Text="{Binding}" TextWrapping="Wrap" MaxWidth="420" LineHeight="18"/></DataTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style TargetType="ProgressBar">
  <Setter Property="Foreground" Value="{StaticResource BrAccent}"/>
  <Setter Property="Background" Value="{StaticResource BrField}"/>
  <Setter Property="BorderThickness" Value="0"/>
</Style>
<Style x:Key="SplitRows" TargetType="GridSplitter">
  <Setter Property="Background" Value="Transparent"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="GridSplitter">
        <Border Background="Transparent"><Border Width="46" Height="4" CornerRadius="2" Background="#3A414C" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style x:Key="SplitCols" TargetType="GridSplitter">
  <Setter Property="Background" Value="Transparent"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="GridSplitter">
        <Border Background="Transparent"><Border Width="4" Height="46" CornerRadius="2" Background="#3A414C" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
'@

$GuiXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="RazAV1" Width="1380" Height="900" MinWidth="960" MinHeight="640"
        WindowStartupLocation="CenterScreen" Background="#000000" Foreground="#D6DAE1"
        FontFamily="Segoe UI" FontSize="13" AllowDrop="True" UseLayoutRounding="True">
  <Window.Resources>
{{RES}}
  </Window.Resources>
  <Grid Margin="16">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <DockPanel Grid.Row="0" Margin="0,0,0,12">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
        <Button x:Name="btnSimple" Content="Simple view" ToolTip="Switch between the simple view [encoder and quality only] and every setting."/>
        <Button x:Name="btnHistory" Content="History"/>
        <Button x:Name="btnSetup" Content="Setup and updates"/>
        <Button x:Name="btnSettings" Content="Settings" Visibility="Collapsed"/>
        <Button x:Name="btnAbout" Content="About" Margin="0"/>
      </StackPanel>
      <StackPanel>
        <TextBlock Text="RazAV1" FontSize="22" FontWeight="Bold" Foreground="#5B9BF0"/>
        <TextBlock x:Name="txtSub" Foreground="#8A919C" Margin="0,2,0,0" Text="1.0"/>
      </StackPanel>
    </DockPanel>

    <TabControl x:Name="tabPages" Grid.Row="1">
     <TabItem x:Name="tabFiles">
      <TabItem.Header><TextBlock x:Name="hdrFiles" Text="FILES" FontSize="13"/></TabItem.Header>
      <DockPanel>
       <Border x:Name="bdStrip" DockPanel.Dock="Top" Style="{StaticResource Card}" Padding="12,6" Margin="0,0,0,10" Visibility="Collapsed" Cursor="Hand"
               ToolTip="Click to open the Encoding page">
         <DockPanel>
           <TextBlock x:Name="txtStripPct" DockPanel.Dock="Right" FontWeight="SemiBold" Foreground="#5B9BF0" Margin="12,0,0,0"/>
           <ProgressBar x:Name="pbStrip" DockPanel.Dock="Bottom" Height="4" Minimum="0" Maximum="100" Margin="0,5,0,0"/>
           <TextBlock x:Name="txtStrip" TextTrimming="CharacterEllipsis"/>
         </DockPanel>
       </Border>
    <Grid x:Name="gridWork">
      <Grid.RowDefinitions>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <Border x:Name="cardQueue" Grid.Row="0" Style="{StaticResource Card}">
        <DockPanel>
          <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,6">
            <WrapPanel x:Name="spQueueTools">
              <Button x:Name="btnAddFiles" Content="Add files" Margin="0,0,6,8" ToolTip="Add video files  [Ctrl+O]"/>
              <Button x:Name="btnAddFolder" Content="Add folder" Margin="0,0,6,8" ToolTip="Add every video in a folder  [Ctrl+Shift+O]"/>
              <Button x:Name="btnRemove" Content="Remove" Margin="0,0,6,8" ToolTip="Remove the selected files from the queue  [Delete]"/>
              <Button x:Name="btnClear" Content="Clear" Margin="0,0,6,8" ToolTip="Empty the queue"/>
              <Button x:Name="btnSelectAll" Content="Select all" Margin="0,0,6,8" ToolTip="Select every file  [Ctrl+A]"/>
              <Button x:Name="btnUp" Content="Up" Padding="10,7" Margin="0,0,6,8" ToolTip="Move the selected files earlier in the queue  [Alt+Up]"/>
              <Button x:Name="btnDown" Content="Down" Padding="10,7" Margin="0,0,16,8" ToolTip="Move the selected files later in the queue  [Alt+Down]"/>
            </WrapPanel>
            <WrapPanel x:Name="spPlanTools">
              <Button x:Name="btnAnalyse" Content="Analyse plan" Margin="0,0,6,8" ToolTip="Runs only the crop scan and the adaptive grain analysis for the selected files, so you can edit the plan before encoding."/>
              <Button x:Name="btnPlan" Content="Edit grain plan" Margin="0,0,6,8" ToolTip="Timeline of the adaptive plan: change the denoise level and grain ISO of any scene."/>
            </WrapPanel>
          </WrapPanel>
          <TextBlock DockPanel.Dock="Bottom" Foreground="#8A919C" Margin="0,8,0,0" TextWrapping="Wrap"
                     Text="Select several files to change them together. Audio and subtitle tracks are picked one file at a time."/>
          <Grid>
            <ListView x:Name="lvQueue" SelectionMode="Extended" Background="Transparent" BorderThickness="0" Foreground="#D6DAE1">
              <ListView.View>
                <GridView>
                  <GridViewColumn Header="FILE" Width="200">
                    <GridViewColumn.CellTemplate>
                      <DataTemplate><TextBlock Text="{Binding Name}" TextTrimming="CharacterEllipsis" ToolTip="{Binding Path}"/></DataTemplate>
                    </GridViewColumn.CellTemplate>
                  </GridViewColumn>
                  <GridViewColumn Header="WORKFLOW" Width="96" DisplayMemberBinding="{Binding WfText}"/>
                  <GridViewColumn Header="GRAIN" Width="122" DisplayMemberBinding="{Binding GrainText}"/>
                  <GridViewColumn Header="ENCODER" Width="76" DisplayMemberBinding="{Binding EncText}"/>
                  <GridViewColumn Header="CRF" Width="44" DisplayMemberBinding="{Binding CrfText}"/>
                  <GridViewColumn Header="DENOISE" Width="76" DisplayMemberBinding="{Binding DnText}"/>
                  <GridViewColumn Header="AUDIO" Width="66" DisplayMemberBinding="{Binding AudioText}"/>
                  <GridViewColumn Header="QUALITY" Width="150" DisplayMemberBinding="{Binding Quality}"/>
                  <GridViewColumn Header="STATUS" Width="120" DisplayMemberBinding="{Binding Status}"/>
                </GridView>
              </ListView.View>
            </ListView>
            <TextBlock x:Name="txtEmpty" Text="Drop films or folders here" HorizontalAlignment="Center" VerticalAlignment="Center" FontSize="18" Foreground="#3A3F47" IsHitTestVisible="False"/>
          </Grid>
        </DockPanel>
      </Border>

      <Border x:Name="cardDetails" Grid.Row="1" Style="{StaticResource Card}" Margin="0,10,0,0">
        <StackPanel>
          <TextBlock Style="{StaticResource Head}" Text="SOURCE" Margin="0,0,0,6"/>
          <TextBlock x:Name="txtSource" TextWrapping="Wrap" Text="No file selected"/>
          <TextBlock x:Name="txtNote" TextWrapping="Wrap" Foreground="#5B9BF0" Margin="0,4,0,0" Visibility="Collapsed"/>
          <TextBlock x:Name="txtWarn" TextWrapping="Wrap" Foreground="#E0B070" Margin="0,4,0,0" Visibility="Collapsed"/>
          <TextBlock TextWrapping="Wrap" Foreground="#8A919C" Margin="0,6,0,0" Text="The settings of the selected files are in the tabs above: Video, Denoise and grain, Audio, Subtitles, Output and Advanced."/>
        </StackPanel>
      </Border>
    </Grid>

      </DockPanel>
     </TabItem>
     <TabItem x:Name="tabVideo">
      <TabItem.Header><TextBlock Text="VIDEO" FontSize="13"/></TabItem.Header>
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="230"/>
          <ColumnDefinition Width="10"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Border x:Name="bdRailVideo" Grid.Column="0" Style="{StaticResource Card}" Padding="8">
          <DockPanel x:Name="dpRail">
            <TextBlock x:Name="txtRail" DockPanel.Dock="Top" Foreground="#8A919C" TextWrapping="Wrap" Margin="2,0,0,6"
                       ToolTip="The files these settings change. Ctrl or Shift to pick several; the queue follows."/>
            <ListBox x:Name="lbRail" SelectionMode="Extended" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
              <ListBox.ItemTemplate>
                <DataTemplate><TextBlock Text="{Binding Name}" TextTrimming="CharacterEllipsis" ToolTip="{Binding Path}"/></DataTemplate>
              </ListBox.ItemTemplate>
            </ListBox>
          </DockPanel>
        </Border>
        <ScrollViewer Grid.Column="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
          <WrapPanel Margin="0,0,0,8">
            <Border x:Name="pgVideoBody" Style="{StaticResource Card}" MaxWidth="790" Margin="0,0,10,10" VerticalAlignment="Stretch">
                <StackPanel Margin="0,0,6,0">
                  <StackPanel>
                    <TextBlock Style="{StaticResource Head}" Text="PROFILE" Margin="0,0,0,4"/>
                    <DockPanel>
                      <Button x:Name="btnSaveProfile" Tag="adv" DockPanel.Dock="Right" Content="Save as..." Margin="8,0,0,0"
                              ToolTip="Saves the settings of this file [every tab] as a new profile, so you can pick them again with one click."/>
                      <ComboBox x:Name="cbProfile"/>
                    </DockPanel>
                    <TextBlock x:Name="txtProfile" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,4,0,0"/>
                    <TextBlock x:Name="txtProfileSum" TextWrapping="Wrap" Foreground="#5B9BF0" Margin="0,4,0,0"
                               ToolTip="What this file will get, with the profile and any changes made in the tabs."/>
                  </StackPanel>
                  <WrapPanel Margin="0,2,0,0">
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="ENCODER"/>
                      <ComboBox x:Name="cbEncoder"/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0" Tag="simple">
                      <TextBlock Style="{StaticResource Head}" Text="QUALITY"/>
                      <ComboBox x:Name="cbSimpleQ" ToolTip="Smaller saves the most space. Better keeps more detail and makes bigger files. Balanced is the middle. Everything else follows the profile."/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0" Tag="adv">
                      <TextBlock Style="{StaticResource Head}" Text="WORKFLOW"/>
                      <ComboBox x:Name="cbWorkflow" ToolTip="Picked from the source when the file is added: film or episode, 1080p or 4K, SDR or HDR."/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0" Tag="adv">
                      <TextBlock Style="{StaticResource Head}" Text="RESOLUTION"/>
                      <ComboBox x:Name="cbResize"/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0" Tag="adv">
                      <TextBlock Style="{StaticResource Head}" Text="CROP"/>
                      <ComboBox x:Name="cbCrop" ToolTip="Auto removes black bars after checking the whole film, so scenes in a taller ratio keep their full picture."/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0" Tag="adv">
                      <TextBlock Style="{StaticResource Head}" Text="QUALITY  [CRF]"/>
                      <DockPanel>
                        <TextBox x:Name="tbCrf" DockPanel.Dock="Right" Width="48" Margin="6,0,0,0" ToolTip="CRF 1-63: lower is better quality and a bigger file. Blank uses the encoder's default."/>
                        <ComboBox x:Name="cbCrfPick" ToolTip="Ready-made choices for this kind of source. Type any number in the box for your own."/>
                      </DockPanel>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0" Tag="adv">
                      <TextBlock Style="{StaticResource Head}" Text="PER-SCENE CRF  [TEST]"/>
                      <ComboBox x:Name="cbSceneCrf" ToolTip="Each chunk of about a minute gets its own CRF [the CRF above, plus or minus 3], so easy and hard scenes end at the same quality. A short sample of every chunk is encoded fast and scored first [about a tenth of the encode time]. Needs VapourSynth and VMAF."/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0" Tag="adv">
                      <TextBlock Style="{StaticResource Head}" Text="SPEED  [PRESET]"/>
                      <StackPanel Orientation="Horizontal">
                        <TextBox x:Name="tbPreset" Width="48" ToolTip="Preset -1 to 13: lower is slower and a little smaller. Blank uses the encoder's default."/>
                        <TextBlock Text="lower = slower, a little smaller" VerticalAlignment="Center" Foreground="#8A919C" Margin="6,0,0,0"/>
                      </StackPanel>
                    </StackPanel>
                  </WrapPanel>
                  <TextBlock x:Name="txtEncoder" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,6,0,0"/>
                  <Button x:Name="btnResetVideo" Tag="adv" Content="Reset this tab to the profile" HorizontalAlignment="Left" Margin="0,10,0,0"
                          ToolTip="Encoder, CRF, preset, resolution and crop go back to what the profile says."/>
                </StackPanel>
            </Border>
            <Border Style="{StaticResource Card}" MaxWidth="430" Margin="0,0,10,10" VerticalAlignment="Stretch">
              <StackPanel>
                <TextBlock Style="{StaticResource Head}" Text="APP DEFAULTS  [for every file; the same as in App settings]" TextWrapping="Wrap" Margin="0,0,0,2"/>
                <TextBlock Text="Default profile for new files" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <ComboBox x:Name="cbAppDefProfile"/>
                <TextBlock Text="Decode the source on the GPU" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <ComboBox x:Name="cbAppHwDec"/>
                <TextBlock Text="Encodes side by side" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <ComboBox x:Name="cbAppParallel"/>
                <TextBlock Text="Crop" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <ComboBox x:Name="cbAppDefCrop"/>
                <CheckBox x:Name="chkAppQuality" Content="Score the preview samples against the source [VMAF, or SSIM when ffmpeg has no libvmaf]" Margin="0,10,0,0"/>
              </StackPanel>
            </Border>
          </WrapPanel>
        </ScrollViewer>
      </Grid>
     </TabItem>
     <TabItem x:Name="tabGrain">
      <TabItem.Header><TextBlock Text="DENOISE AND GRAIN" FontSize="13"/></TabItem.Header>
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="230"/>
          <ColumnDefinition Width="10"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Border x:Name="bdRailGrain" Grid.Column="0" Style="{StaticResource Card}" Padding="8"/>
        <ScrollViewer Grid.Column="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
          <WrapPanel Margin="0,0,0,8">
            <Border x:Name="pgGrainBody" Style="{StaticResource Card}" MaxWidth="790" Margin="0,0,10,10" VerticalAlignment="Stretch">
                <StackPanel Margin="0,0,6,0">
                  <WrapPanel>
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="GRAIN" Margin="0,0,0,4"/>
                      <ComboBox x:Name="cbMode"/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="AMOUNT" Margin="0,0,0,4"/>
                      <ComboBox x:Name="cbGrain"/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="GRAIN ISO"/>
                      <ComboBox x:Name="cbGrainIso" ToolTip="Strength of the grain put back. Auto follows the amount [200, 400 or 800]. With the adaptive plan this is the ISO at the film's typical grain; scenes go up or down from it."/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="GRAIN STRENGTH"/>
                      <ComboBox x:Name="cbGrainStr" ToolTip="How much of the grain the denoiser removed is put back as film grain synthesis. 100% puts back as much as was removed [measured per scene]. Players that skip film grain show none either way."/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="GRAIN SHAPE"/>
                      <ComboBox x:Name="cbGrainShape" ToolTip="How the grain put back clumps together. Like the film: the size of the film's own grain is measured [once per film] and the player draws grain of the same size. Fine is the single-pixel grain of 1.1. It costs no bits: the player draws the grain. Needs a measured plan; press Analyse plan again after changing it."/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="COLOUR GRAIN"/>
                      <ComboBox x:Name="cbGrainColor" ToolTip="Film grain is in the colour too, not only in the brightness. Like the film: how much colour grain the film has is measured with its grain [once per film] and the player draws as much back, in proportion to what was removed. Off: brightness grain only, as before 1.2. Needs a measured plan [Measure the film's grain]; no new analysis is needed after changing it."/>
                    </StackPanel>
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="DENOISER"/>
                      <ComboBox x:Name="cbDenoiser" ToolTip="KNLMeansCL runs on the GPU through VapourSynth, for every workflow except anime. None encodes the source as it is [static mode only]."/>
                    </StackPanel>
                  </WrapPanel>
                  <TextBlock x:Name="txtPlan" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,6,0,0"/>
                  <TextBlock x:Name="txtDnNote" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,4,0,0"/>
                  <StackPanel x:Name="spKnlm">
                    <TextBlock Style="{StaticResource Head}" Text="GPU DENOISE"/>
                    <WrapPanel>
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <ComboBox x:Name="cbKnlmScale" ToolTip="Multiplies the denoise strength. Lower keeps more of the film's own grain and texture; higher removes more and makes smaller files. With a measured plan, press Analyse plan again after changing it."/>
                      </StackPanel>
                      <CheckBox x:Name="chkKnlmAuto" Content="Measure the film's grain  [each scene gets its own strength]" VerticalAlignment="Center" Margin="0,4,12,4"
                                ToolTip="Before the plan is made, the film's grain is measured on the GPU [once per film, then cached]. Every scene then gets the strength that removes about 80% of its grain, and the grain put back is what was removed. Off: the film-relative plan of 1.0 [levels around the film's typical grain]."/>
                      <CheckBox x:Name="chkSkin" Content="Protect skin  [gentler on faces]" VerticalAlignment="Center" Margin="0,4,12,4"
                                ToolTip="Skin-coloured areas [every skin tone] keep part of the source, so faces keep their pores and texture. Only skin is treated differently; the rest of the frame is denoised as usual."/>
                      <CheckBox x:Name="chkLowLight" Content="Protect low light  [dim rooms, coloured light]" VerticalAlignment="Center" Margin="0,4,12,4"
                                ToolTip="Dim areas keep part of the source, in brightness and in colour, so faces and colours under red, blue or green light stay closer to the film instead of smooth and blotchy. Nothing is brightened. Costs a little more in dim scenes."/>
                      <CheckBox x:Name="chkProtect" Content="Protect detail  [edges and texture]" VerticalAlignment="Center" Margin="0,4,0,4"
                                ToolTip="Edges and textured areas [hair, beards, fabric, eyes] keep up to half of the source, so the denoise works mostly on flat areas like skies, walls and skin. Costs a little CPU."/>
                    </WrapPanel>
                    <WrapPanel Margin="0,6,0,0">
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <TextBlock Style="{StaticResource Head}" Text="FRAMES COMPARED  [d]"/>
                        <ComboBox x:Name="cbKnlmD" ToolTip="How many frames before and after each frame KNLMeansCL looks at. More frames separate grain from detail better and use more GPU; on a strong GPU this usually costs no speed, because the CPU encoder is the slower part."/>
                      </StackPanel>
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <TextBlock Style="{StaticResource Head}" Text="SEARCH AREA  [a]"/>
                        <ComboBox x:Name="cbKnlmA" ToolTip="How far around each pixel KNLMeansCL looks for similar areas. Wider finds more matches and uses more GPU. A change can make each denoise level a little stronger or gentler, so check the preview."/>
                      </StackPanel>
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <TextBlock Style="{StaticResource Head}" Text="GRAIN REMOVED"/>
                        <ComboBox x:Name="cbKnlmRemove" ToolTip="How much of each scene's grain the measured plan removes [its energy]; the rest stays as real grain and the removed part comes back as film grain synthesis. Less keeps more real texture and makes bigger files. Press Analyse plan again after changing it."/>
                      </StackPanel>
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <TextBlock Style="{StaticResource Head}" Text="PER SCENE"/>
                        <ComboBox x:Name="cbKnlmAdapt" ToolTip="Lets each scene's removal move around the share above, from what was measured: grainier and faster scenes lose more of their grain, darker and cleaner ones keep more. The grain put back still matches what was removed. Press Analyse plan again after changing it."/>
                      </StackPanel>
                    </WrapPanel>
                  </StackPanel>
                  <Button x:Name="btnResetGrain" Content="Reset this tab to the profile" HorizontalAlignment="Left" Margin="0,10,0,0"
                          ToolTip="Grain, grain ISO, denoiser and GPU strength go back to what the profile says."/>
                </StackPanel>
            </Border>
            <Border Style="{StaticResource Card}" MaxWidth="430" Margin="0,0,10,10" VerticalAlignment="Stretch">
              <StackPanel>
                <TextBlock Style="{StaticResource Head}" Text="APP DEFAULTS  [for every file; the same as in App settings]" TextWrapping="Wrap" Margin="0,0,0,2"/>
                <TextBlock Text="KNLMEANSCL GPU DEVICE  [set by Find the fastest GPU]" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <TextBox x:Name="tbAppDevice" Width="70" HorizontalAlignment="Left"/>
                <TextBlock Text="Find the fastest GPU and the speed tests are in App settings. Picture tuning [denoise, grain, dark scenes] stays with each profile." Foreground="#8A919C" Margin="0,8,0,0" TextWrapping="Wrap"/>
              </StackPanel>
            </Border>
          </WrapPanel>
        </ScrollViewer>
      </Grid>
     </TabItem>
     <TabItem x:Name="tabAudio">
      <TabItem.Header><TextBlock Text="AUDIO" FontSize="13"/></TabItem.Header>
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="230"/>
          <ColumnDefinition Width="10"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Border x:Name="bdRailAudio" Grid.Column="0" Style="{StaticResource Card}" Padding="8"/>
        <ScrollViewer Grid.Column="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
          <WrapPanel Margin="0,0,0,8">
            <Border x:Name="pgAudioBody" Style="{StaticResource Card}" MaxWidth="790" Margin="0,0,10,10" VerticalAlignment="Stretch">
                <StackPanel Margin="0,0,6,0">
                  <TextBlock Style="{StaticResource Head}" Text="AUDIO TRACK" Margin="0,0,0,4"/>
                  <ComboBox x:Name="cbAudio" ToolTip="Picked when the file is added: your language, not commentary, the most channels."/>
                  <WrapPanel Margin="0,2,0,0">
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="SECOND TRACK"/>
                      <ComboBox x:Name="cbAud2Mode"
                                ToolTip="A second language in the same file, for example the original plus a dub. Same as the main track: the same Opus, loudness and dialogue steps, with its own channels. Kept as it is: copied untouched. The main track stays the default."/>
                    </StackPanel>
                    <StackPanel Width="472" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="WHICH TRACK"/>
                      <ComboBox x:Name="cbAudio2" ToolTip="Automatic: the best track in another language than the main one, not commentary."/>
                    </StackPanel>
                  </WrapPanel>
                  <WrapPanel Margin="0,2,0,0">
                    <StackPanel Width="230" Margin="0,0,12,0">
                      <TextBlock Style="{StaticResource Head}" Text="FORMAT"/>
                      <ComboBox x:Name="cbAudFormat"/>
                    </StackPanel>
                    <WrapPanel x:Name="spAudOpus">
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <TextBlock Style="{StaticResource Head}" Text="CHANNELS"/>
                        <ComboBox x:Name="cbAudChannels"/>
                      </StackPanel>
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <TextBlock Style="{StaticResource Head}" Text="BITRATE"/>
                        <StackPanel Orientation="Horizontal">
                          <TextBox x:Name="tbAudKbps" Width="60" ToolTip="kb/s. Blank = by channel count: stereo 160, 5.1 256 [or the profile's], 6.1 320, 7.1 384."/>
                          <TextBlock Text="kb/s  [blank = automatic]" VerticalAlignment="Center" Foreground="#8A919C" Margin="6,0,0,0"/>
                        </StackPanel>
                      </StackPanel>
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <TextBlock Style="{StaticResource Head}" Text="LOUDNESS"/>
                        <CheckBox x:Name="chkAudNorm" Content="Even it out  [EBU R128]" Margin="0,5,0,0"
                                  ToolTip="Every film plays at the same level. The whole track is measured first, then raised or lowered by one fixed amount, so quiet and loud scenes keep their distance; only the loudest peaks are held back. Off: the level stays exactly as on the disc."/>
                        <ComboBox x:Name="cbAudLoud" Margin="0,6,0,0"
                                  ToolTip="How loud every film plays [LUFS]. -16 is what 1.1.0 and older made. Quieter targets leave more room for explosions, so less of the peaks is held back."/>
                      </StackPanel>
                      <StackPanel Width="230" Margin="0,0,12,0">
                        <TextBlock Style="{StaticResource Head}" Text="DIALOGUE"/>
                        <ComboBox x:Name="cbAudDialog"
                                  ToolTip="Films keep the voices in the centre channel. Raising only that channel makes speech clearer without touching music and effects. Stereo mixes made from 5.1 get it too."/>
                      </StackPanel>
                    </WrapPanel>
                  </WrapPanel>
                  <TextBlock x:Name="txtAudNote" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,6,0,0"/>
                  <Button x:Name="btnResetAudio" Content="Reset this tab to the profile" HorizontalAlignment="Left" Margin="0,10,0,0"
                          ToolTip="Format, channels, bitrate and loudness go back to what the profile [or Settings > Defaults] says."/>
                </StackPanel>
            </Border>
            <Border Style="{StaticResource Card}" MaxWidth="430" Margin="0,0,10,10" VerticalAlignment="Stretch">
              <StackPanel>
                <TextBlock Style="{StaticResource Head}" Text="APP DEFAULTS  [for every file; the same as in App settings]" TextWrapping="Wrap" Margin="0,0,0,2"/>
                <TextBlock Text="PREFERRED AUDIO LANGUAGE  [eng, rum, jpn, ...]" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <TextBox x:Name="tbAppLang" Width="90" HorizontalAlignment="Left"/>
                <TextBlock Text="Audio" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <ComboBox x:Name="cbAppAudFormat"/>
                <ComboBox x:Name="cbAppAudCh" Margin="0,6,0,0"/>
                <CheckBox x:Name="chkAppAudNorm" Content="Even out the loudness  [EBU R128]" Margin="0,8,0,0"/>
                <ComboBox x:Name="cbAppAudLoud" Margin="0,6,0,0"/>
                <ComboBox x:Name="cbAppAudDialog" Margin="0,6,0,0"/>
              </StackPanel>
            </Border>
          </WrapPanel>
        </ScrollViewer>
      </Grid>
     </TabItem>
     <TabItem x:Name="tabSubs">
      <TabItem.Header><TextBlock Text="SUBTITLES" FontSize="13"/></TabItem.Header>
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="230"/>
          <ColumnDefinition Width="10"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Border x:Name="bdRailSubs" Grid.Column="0" Style="{StaticResource Card}" Padding="8"/>
        <ScrollViewer Grid.Column="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
          <WrapPanel Margin="0,0,0,8">
            <Border x:Name="pgSubsBody" Style="{StaticResource Card}" Width="620" Margin="0,0,10,10" VerticalAlignment="Stretch">
              <StackPanel>
                <TextBlock Style="{StaticResource Head}" Text="SUBTITLES  [kept tracks go into the file in this order; fonts come along]" Margin="0,0,0,4"/>
                <ListBox x:Name="lbSubs" SelectionMode="Single" MinHeight="180" MaxHeight="340" ScrollViewer.HorizontalScrollBarVisibility="Auto" ScrollViewer.VerticalScrollBarVisibility="Auto"/>
                <WrapPanel Margin="0,8,0,6">
                  <Button x:Name="btnSubToggle" Content="Keep / drop" Margin="0,0,6,6" ToolTip="Keep the selected track, or drop it. Double-click a track does the same."/>
                  <Button x:Name="btnSubUp" Content="Up" Margin="0,0,6,6" ToolTip="Move the selected kept track earlier"/>
                  <Button x:Name="btnSubDown" Content="Down" Margin="0,0,6,6" ToolTip="Move the selected kept track later"/>
                  <Button x:Name="btnSubAdd" Content="Add file..." Margin="0,0,6,6" ToolTip="Adds a subtitle file [.srt] from anywhere to the selected film: its language, SDH and forced are guessed from the name and the text, you confirm them, and it is copied next to the film under the name RazAV1 reads [Film.rum.srt] and kept. Old encodings are converted in the encode."/>
                  <Button x:Name="btnSubConvert" Content="Convert to UTF-8..." Margin="0,0,6,6" ToolTip="Saves a UTF-8 copy of a subtitle file in an old encoding [Windows-1250, ISO-8859-2, broken letters, Romanian s and t with a cedilla], next to the film as Film.rum.utf8.srt; the original stays as it is. Converts the subtitle file selected in the list, or asks for files when a track from the film is selected. The encode converts kept files by itself; this is for using the file outside RazAV1."/>
                  <Button x:Name="btnSubRefresh" Content="Refresh" Margin="0,0,6,6" ToolTip="Looks again for subtitle files next to the films in the queue. A file you deleted leaves the list [the picture track it was read from takes its place again]; a new file shows up, dropped until you keep it."/>
                </WrapPanel>
                <Grid Margin="0,2,0,4">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                  </Grid.RowDefinitions>
                  <TextBlock Grid.Row="0" Grid.Column="0" Text="On by default" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,12,6"/>
                  <ComboBox x:Name="cbSubDefault" Grid.Row="0" Grid.Column="1" MaxWidth="320" HorizontalAlignment="Left" MinWidth="230" Margin="0,0,0,6" ToolTip="Which subtitle the player switches on by itself. Forced tracks [signs, foreign dialogue] keep their forced flag."/>
                  <TextBlock Grid.Row="1" Grid.Column="0" Text="Image subtitles" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,12,6"/>
                  <ComboBox x:Name="cbSubOcr" Grid.Row="1" Grid.Column="1" MaxWidth="320" HorizontalAlignment="Left" MinWidth="230" Margin="0,0,0,6" ToolTip="Blu-ray subtitles are pictures [PGS]. They can be read to text [SRT] with the OCR built into Windows while the film encodes: text is a few hundred KB instead of tens of MB, can be restyled by the player and searched. The language of each track picks the OCR language [Windows needs that language with its OCR feature]. A track that cannot be read stays a picture."/>
                </Grid>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource Card}" MaxWidth="560" Margin="0,0,10,10" VerticalAlignment="Stretch">
              <StackPanel>
                <TextBlock Style="{StaticResource Head}" Text="APP DEFAULTS  [for every file; the same as in App settings]" TextWrapping="Wrap" Margin="0,0,0,2"/>
                <CheckBox x:Name="chkAppAiOcr" Content="Use AI OCR when it is downloaded  [GLM-OCR, Setup and updates]" Margin="0,8,0,0"/>
                <CheckBox x:Name="chkAppTess" Content="Use Tesseract when it is downloaded  [a third reader for the subtitles in doubt]" Margin="0,8,0,0"/>
                <CheckBox x:Name="chkAppAiHeavy" Content="Use the heavier AI when it is downloaded  [Qwen3-VL, for the subtitles in doubt]" Margin="0,8,0,0"/>
                <TextBlock x:Name="txtAppAiOcr" Foreground="#8A919C" Margin="0,4,0,0" TextWrapping="Wrap"/>
                <Button x:Name="btnAppSetup" Content="Setup and updates" HorizontalAlignment="Left" Margin="0,8,0,0" ToolTip="Download the other readers and switch them on or off there: AI OCR [GLM-OCR], Tesseract, the heavier AI [Qwen3-VL]. They apply to every film."/>
                <Border BorderBrush="{StaticResource BrLine}" BorderThickness="0,1,0,0" Margin="0,10,0,6"/>
                <TextBlock Style="{StaticResource Head}" Text="OCR  [image subtitles read to text]" Margin="0,0,0,6"/>
                <WrapPanel>
                  <Button x:Name="btnSubOcrTest" Content="Test OCR on this track" Margin="0,0,6,6" ToolTip="Reads the first subtitles of the selected picture track [from the first 20 minutes] and shows the text, so you can see how well it reads before the encode. Takes a few seconds to a minute."/>
                  <Button x:Name="btnSubOcrNow" Content="Read to SRT now" Margin="0,0,6,6" ToolTip="Reads the whole selected picture track to text now and saves it next to the film: Film.eng.ocr.srt when read by Windows OCR and the fixes, Film.eng.ai.srt when the AI OCR read it too [.sdh and .forced added for those tracks], so both reads can sit side by side. It then shows up in this list like the other tracks: move it up or down and make it the default. You can open the file and fix it before the encode. A track with its file is not read again during the encode. Press again to stop."/>
                  <Button x:Name="btnSubOcrHist" Content="OCR history..." Margin="0,0,6,6" ToolTip="The reads kept from comparisons with a reference SRT, for every language: how many lines and words each read got wrong, the most common mistakes and the fixes learned from them."/>
                  <Button x:Name="btnSubWords" Content="Word base..." Margin="0,0,6,6" ToolTip="Builds the word base of a language from ordinary SRT files of any films [they do not need to match anything you read]: how often each word and each two words are written. The OCR uses it to put back accents real text writes in that place. Only the counts are kept. Files with too few accents [many SRTs online have none] are left out and listed."/>
                </WrapPanel>
                <StackPanel Margin="0,2,0,0">
                  <CheckBox x:Name="chkSubOcrInk" Content="Accents from the picture" Margin="0,0,0,6" ToolTip="Romanian: each word's letters are matched with their own marks in the picture, and a comma under t or s, a breve or circumflex over a, a circumflex over i that the OCR left out is put in [fata gets its t-comma when the comma is there]. Accents are only put in, and only when that makes a real word."/>
                  <CheckBox x:Name="chkSubOcrWords" Content="Use the word base" Margin="0,0,0,6" ToolTip="The OCR of this film uses the word base of its language [Word base...]: a word is changed into another form of itself with other accents only when the words around it clearly ask for that form in real text, or when its own form never turns up in real text."/>
                  <CheckBox x:Name="chkSubOcrFixes" Content="Use learned OCR fixes" Margin="0,0,0,6" ToolTip="The OCR of this film uses the fixes learned from the OCR history of its language: a word read wrong in two films or more, the same way, and never right as read. A fix that later turns out wrong is dropped by itself."/>
                  <CheckBox x:Name="chkSubOcrLearn" Content="Keep OCR results compared with a reference" Margin="0,0,0,6" ToolTip="When an OCR read of this film is compared with a reference SRT [in the OCR window], the result is kept in the OCR history next to the app: how many lines and words were wrong, and every word read wrong with the right one [the last 50 tracks of each language]. The fixes are learned from it."/>
                </StackPanel>
                <TextBox x:Name="tbSubOcrLog" Text="OCR log: Test OCR and Read to SRT now show their steps here." Foreground="#8A919C" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12" Height="140" Margin="0,4,0,0" VerticalScrollBarVisibility="Auto" ToolTip="What the OCR is doing now: Windows OCR, the AI OCR, Tesseract and the heavier AI, step by step. It stays here after the run."/>
              </StackPanel>
            </Border>
          </WrapPanel>
        </ScrollViewer>
      </Grid>
     </TabItem>
     <TabItem x:Name="tabOutput">
      <TabItem.Header><TextBlock Text="OUTPUT" FontSize="13"/></TabItem.Header>
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="230"/>
          <ColumnDefinition Width="10"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Border x:Name="bdRailOutput" Grid.Column="0" Style="{StaticResource Card}" Padding="8"/>
        <ScrollViewer Grid.Column="2" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
          <WrapPanel Margin="0,0,0,8">
            <Border x:Name="pgOutputBody" Style="{StaticResource Card}" MaxWidth="790" Margin="0,0,10,10" VerticalAlignment="Stretch">
                <StackPanel Margin="0,0,6,0">
                  <TextBlock Style="{StaticResource Head}" Text="FOLDER" Margin="0,0,0,4"/>
                  <ComboBox x:Name="cbOutWhere" Width="300" HorizontalAlignment="Left"/>
                  <DockPanel x:Name="dpOutDir" Margin="0,6,0,0">
                    <Button x:Name="btnOutBrowse" DockPanel.Dock="Right" Content="Browse..." Margin="8,0,0,0"/>
                    <TextBox x:Name="tbOutDir" ToolTip="The folder is created if it does not exist. The grain plan, preview reel and log go here too."/>
                  </DockPanel>
                  <TextBlock Style="{StaticResource Head}" Text="FILE NAME"/>
                  <TextBox x:Name="tbOutName" FontFamily="Consolas"/>
                  <TextBlock TextWrapping="Wrap" Foreground="#8A919C" Margin="0,4,0,0"
                             Text="{}{name} source file name, {res} workflow and size, {grain} grain, {encoder}, {crf}. .mkv is added."/>
                  <TextBlock x:Name="txtOutPreview" TextWrapping="Wrap" Foreground="#5B9BF0" Margin="0,4,0,0"/>
                  <TextBlock Style="{StaticResource Head}" Text="IF THE FILE ALREADY EXISTS"/>
                  <ComboBox x:Name="cbOutExists" Width="300" HorizontalAlignment="Left"/>
                  <Button x:Name="btnResetOutput" Content="Reset this tab to the profile" HorizontalAlignment="Left" Margin="0,12,0,0"
                          ToolTip="Folder, name and the existing-file rule go back to what the profile [or Settings > Defaults] says."/>
                </StackPanel>
            </Border>
            <Border Style="{StaticResource Card}" MaxWidth="430" Margin="0,0,10,10" VerticalAlignment="Stretch">
              <StackPanel>
                <TextBlock Style="{StaticResource Head}" Text="APP DEFAULTS  [for every file; the same as in App settings]" TextWrapping="Wrap" Margin="0,0,0,2"/>
                <TextBlock Text="Output" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <TextBox x:Name="tbAppOutDir" ToolTip="Folder for finished files. Blank = next to the source."/>
                <TextBlock Text="Name" Foreground="#8A919C" Margin="0,8,0,3" TextWrapping="Wrap"/>
                <TextBox x:Name="tbAppOutName" FontFamily="Consolas" ToolTip="{}{name} {res} {grain} {encoder} {crf}"/>
                <ComboBox x:Name="cbAppOutExists" Margin="0,6,0,0" ToolTip="When the file already exists"/>
              </StackPanel>
            </Border>
          </WrapPanel>
        </ScrollViewer>
      </Grid>
     </TabItem>
     <TabItem x:Name="tabPgAdv" Tag="adv">
      <TabItem.Header><TextBlock Text="ADVANCED" FontSize="13"/></TabItem.Header>
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="230"/>
          <ColumnDefinition Width="10"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Border x:Name="bdRailAdv" Grid.Column="0" Style="{StaticResource Card}" Padding="8"/>
        <Border x:Name="pgAdvBody" Grid.Column="2" Style="{StaticResource Card}">
          <TabControl x:Name="tabDetails">
            <TabItem x:Name="tabAdv" Header="Encoder options">
              <ScrollViewer VerticalScrollBarVisibility="Auto">
                <StackPanel Margin="0,0,6,0">
                  <TextBlock Style="{StaticResource Head}" Text="ENCODER OPTIONS  [blank = profile or encoder default]" Margin="0,0,0,6"/>
                  <WrapPanel>
                    <StackPanel Orientation="Horizontal" Margin="0,0,14,6">
                      <TextBlock Text="Keyframes" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,6,0"/>
                      <TextBox x:Name="tbKeyint" Width="56" ToolTip="Frames between keyframes [240], or seconds [10s]. Blank uses the workflow's or the encoder's default."/>
                    </StackPanel>
                    <StackPanel Orientation="Horizontal" Margin="0,0,14,6">
                      <TextBlock Text="Tune" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,6,0"/>
                      <TextBox x:Name="tbTune" Width="40" ToolTip="--tune: 0 = visual quality, 1 = PSNR, 2 = SSIM [forks add more, see their docs]. Blank = profile or encoder default."/>
                    </StackPanel>
                    <StackPanel Orientation="Horizontal" Margin="0,0,14,6">
                      <TextBlock Text="Variance boost" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,6,0"/>
                      <TextBox x:Name="tbVboost" Width="40" ToolTip="0 = off, 1-4 = more bits for flat, low-contrast areas [skin, skies, dark scenes]. Blank = profile or encoder default."/>
                    </StackPanel>
                    <StackPanel Orientation="Horizontal" Margin="0,0,0,6">
                      <TextBlock Text="Synthetic grain" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,6,0"/>
                      <TextBox x:Name="tbFilmGrain" Width="40" ToolTip="0-50: SVT-AV1's own film grain, only used when no grain table is chosen. Blank or 0 = off."/>
                    </StackPanel>
                  </WrapPanel>
                  <TextBlock Style="{StaticResource Head}" Text="SWITCHES"/>
                  <CheckBox x:Name="chkDarkTune" Content="Dark-scene tuning  [more bits for dark frames, smoother gradients]"
                            ToolTip="--luminance-qp-bias and quantisation matrices [--enable-qm], as in RAZ Triangle. Works with every encoder."/>
                  <CheckBox x:Name="chkSceneKf" Content="Keyframes on scene cuts  [experimental]" Margin="0,8,0,0"
                            ToolTip="Puts keyframes on the main scene cuts [--force-key-frames], at least 2 s apart. Better seeking and no quality dip right after a cut, a slightly bigger file. Uses the scan of the adaptive plan, or scans the film once before the encode."/>
                  <TextBlock Text="Extra options, passed to the encoder as typed" Foreground="#8A919C" Margin="0,14,0,4"/>
                  <TextBox x:Name="tbSvtParams" FontFamily="Consolas" TextWrapping="Wrap" MinHeight="44" AcceptsReturn="False"
                           ToolTip="For example: --tune 2 --enable-tf 0. They come last, so they override anything the profile sets. Checked against this encoder's --help when you press Start."/>
                  <TextBlock x:Name="txtParams" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,4,0,0"/>
                  <Button x:Name="btnResetAdv" Content="Reset this tab to the profile" HorizontalAlignment="Left" Margin="0,14,0,0"
                          ToolTip="Keyframes, tune, variance boost, synthetic grain, the switches and the extra options go back to what the profile says."/>
                </StackPanel>
              </ScrollViewer>
            </TabItem>
            <TabItem x:Name="tabSource" Header="Source">
              <DockPanel>
                <TextBlock DockPanel.Dock="Top" Style="{StaticResource Head}" Text="WHAT IS IN THE FILE  [read only]" Margin="0,0,0,4"/>
                <TextBox x:Name="tbSrcInfo" IsReadOnly="True" FontFamily="Consolas" FontSize="12" TextWrapping="NoWrap"
                         VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" Background="#050607" BorderBrush="#1A1E25"/>
              </DockPanel>
            </TabItem>
            <TabItem x:Name="tabCommand" Header="Command">
              <DockPanel>
                <DockPanel DockPanel.Dock="Top" Margin="0,0,0,4">
                  <Button x:Name="btnCopyCmd" DockPanel.Dock="Right" Content="Copy" Margin="8,0,0,0"/>
                  <TextBlock Style="{StaticResource Head}" Text="WHAT THE ENGINE RUNS FOR THIS FILE  [read only]" Margin="0,4,0,0" TextWrapping="Wrap"/>
                </DockPanel>
                <TextBox x:Name="tbCmd" IsReadOnly="True" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap"
                         VerticalScrollBarVisibility="Auto" Background="#050607" BorderBrush="#1A1E25"/>
              </DockPanel>
            </TabItem>
          </TabControl>
        </Border>
      </Grid>
     </TabItem>
     <TabItem x:Name="tabEncoding">
      <TabItem.Header><TextBlock x:Name="hdrEncoding" Text="ENCODING" FontSize="13"/></TabItem.Header>
    <Grid x:Name="gridRun">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
    </Grid.RowDefinitions>
    <Border Grid.Row="0" Style="{StaticResource Card}">
      <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" MaxHeight="420">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="20"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0">
          <DockPanel>
            <TextBlock x:Name="txtPct" DockPanel.Dock="Right" FontSize="15" FontWeight="SemiBold" Foreground="#5B9BF0"/>
            <TextBlock x:Name="txtNow" Text="Idle" FontSize="15" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
          </DockPanel>
          <TextBlock x:Name="txtStage" Text="Add files, check the settings, then press Start." Foreground="#8A919C" Margin="0,2,0,8" TextWrapping="Wrap"/>
          <ProgressBar x:Name="pb" Height="8" Minimum="0" Maximum="100" Value="0"/>
          <UniformGrid x:Name="wpStats" Rows="1" Margin="0,10,0,0">
            <Border Style="{StaticResource Tile}"><StackPanel><TextBlock Style="{StaticResource StatLabel}" Text="ESTIMATED SIZE"/><Viewbox StretchDirection="DownOnly" HorizontalAlignment="Left"><TextBlock x:Name="stSize" Style="{StaticResource Stat}" Text="-"/></Viewbox><TextBlock x:Name="stSizeSub" Style="{StaticResource StatSub}"/></StackPanel></Border>
            <Border Style="{StaticResource Tile}"><StackPanel><TextBlock Style="{StaticResource StatLabel}" Text="TIME LEFT"/><Viewbox StretchDirection="DownOnly" HorizontalAlignment="Left"><TextBlock x:Name="stEta" Style="{StaticResource Stat}" Text="-"/></Viewbox><TextBlock x:Name="stEtaSub" Style="{StaticResource StatSub}"/></StackPanel></Border>
            <Border Style="{StaticResource Tile}"><StackPanel><TextBlock Style="{StaticResource StatLabel}" Text="AVERAGE SPEED"/><Viewbox StretchDirection="DownOnly" HorizontalAlignment="Left"><TextBlock x:Name="stSpeed" Style="{StaticResource Stat}" Text="-"/></Viewbox><TextBlock x:Name="stSpeedSub" Style="{StaticResource StatSub}"/></StackPanel></Border>
            <Border Style="{StaticResource Tile}"><StackPanel><TextBlock Style="{StaticResource StatLabel}" Text="BITRATE"/><Viewbox StretchDirection="DownOnly" HorizontalAlignment="Left"><TextBlock x:Name="stRate" Style="{StaticResource Stat}" Text="-"/></Viewbox><TextBlock x:Name="stRateSub" Style="{StaticResource StatSub}"/></StackPanel></Border>
            <Border Style="{StaticResource Tile}"><StackPanel><TextBlock Style="{StaticResource StatLabel}" Text="FRAMES"/><Viewbox StretchDirection="DownOnly" HorizontalAlignment="Left"><TextBlock x:Name="stFrames" Style="{StaticResource Stat}" Text="-"/></Viewbox><TextBlock x:Name="stFramesSub" Style="{StaticResource StatSub}"/></StackPanel></Border>
          </UniformGrid>
        </StackPanel>
        <StackPanel Grid.Column="2" MinWidth="300" MaxWidth="460">
          <TextBlock x:Name="txtEstimate" Margin="0,0,0,6" TextWrapping="Wrap"/>
          <TextBlock x:Name="txtQuality" Margin="0,0,0,10" TextWrapping="Wrap" Foreground="#8A919C"/>
          <WrapPanel>
            <Button x:Name="btnReel" Content="Open preview reel" IsEnabled="False" Margin="0,0,8,8"/>
            <Button x:Name="btnApprove" Style="{StaticResource AccentButton}" Content="Encode" IsEnabled="False" Margin="0,0,8,8"/>
            <Button x:Name="btnHold" Content="Wait, I am watching" IsEnabled="False" Margin="0,0,8,8"/>
            <Button x:Name="btnSkip" Content="Skip file" IsEnabled="False" Margin="0,0,8,8"/>
            <Button x:Name="btnOpenOut" Content="Open folder" Visibility="Collapsed" Margin="0,0,8,8" ToolTip="Opens the folder of the last finished file"/>
            <Button x:Name="btnPlayOut" Content="Play result" Visibility="Collapsed" Margin="0,0,8,8" ToolTip="Plays the last finished file"/>
          </WrapPanel>
          <DockPanel x:Name="dpDone" Visibility="Collapsed" Margin="0,4,0,0">
            <Button x:Name="btnDoneCancel" DockPanel.Dock="Right" Content="Cancel" Margin="8,0,0,0"/>
            <TextBlock x:Name="txtDone" VerticalAlignment="Center" Foreground="#5B9BF0" TextWrapping="Wrap"/>
          </DockPanel>
        </StackPanel>
      </Grid>
      </ScrollViewer>
    </Border>

    <Border Grid.Row="1" Style="{StaticResource Card}" Padding="12,8" Margin="0,10,0,0">
      <DockPanel>
        <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6">
          <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
            <CheckBox x:Name="chkFollow" Content="Follow" IsChecked="True" VerticalAlignment="Center" Margin="0,0,12,0"/>
            <Button x:Name="btnDiag" Content="Copy diagnostics" Padding="10,3" ToolTip="Copies versions, settings and the latest log lines, ready to paste into a GitHub issue."/>
            <Button x:Name="btnCopyLog" Content="Copy" Padding="10,3"/>
            <Button x:Name="btnClearLog" Content="Clear" Padding="10,3"/>
            <Button x:Name="btnLogs" Content="Open logs folder" Padding="10,3" Margin="0"/>
          </StackPanel>
          <TextBlock Text="ENGINE OUTPUT" Style="{StaticResource Head}" Margin="0,3,0,0"/>
        </DockPanel>
        <Border Background="#050607" BorderBrush="#1A1E25" BorderThickness="1" CornerRadius="6">
          <DockPanel>
            <Border DockPanel.Dock="Bottom" BorderBrush="#1A1E25" BorderThickness="0,1,0,0" Padding="8,3">
              <Grid x:Name="gridLive">
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="0"/>
                  <ColumnDefinition Width="0"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="txtLive" Grid.Column="0" FontFamily="Consolas" FontSize="12" Foreground="#5B9BF0" TextTrimming="CharacterEllipsis" Text=" "/>
                <TextBlock x:Name="txtLive2" Grid.Column="1" FontFamily="Consolas" FontSize="12" Foreground="#5B9BF0" TextTrimming="CharacterEllipsis" Margin="16,0,0,0" Text=""/>
                <TextBlock x:Name="txtLive3" Grid.Column="2" FontFamily="Consolas" FontSize="12" Foreground="#5B9BF0" TextTrimming="CharacterEllipsis" Margin="16,0,0,0" Text=""/>
              </Grid>
            </Border>
            <TextBox x:Name="tbLog" IsReadOnly="True" FontFamily="Consolas" FontSize="12" Background="Transparent" Foreground="#B9BFC9"
                     BorderThickness="0" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap" Padding="4"/>
          </DockPanel>
        </Border>
      </DockPanel>
    </Border>
    </Grid>
     </TabItem>
     <TabItem x:Name="tabApp">
      <TabItem.Header><TextBlock Text="APP SETTINGS" FontSize="13"/></TabItem.Header>
      <Border x:Name="bdAppSettings" Style="{StaticResource Card}" Padding="0"/>
     </TabItem>
    </TabControl>

    <Border x:Name="cardControl" Grid.Row="2" Style="{StaticResource Card}" Padding="14,8" Margin="0,10,0,0">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <WrapPanel x:Name="wpGlobal" Grid.Column="0" VerticalAlignment="Center" Margin="0,0,12,0">
          <StackPanel Orientation="Horizontal" Margin="0,4,16,4">
            <TextBlock Text="CPU" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0"/>
            <ComboBox x:Name="cbCpu" Width="230"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" Margin="0,4,16,4">
            <TextBlock Text="When done" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0"/>
            <ComboBox x:Name="cbDone" Width="110"/>
          </StackPanel>
          <CheckBox x:Name="chkApprove" Content="Ask me after the preview  [Wait or Skip; with VapourSynth the encode goes on meanwhile]" VerticalAlignment="Center" IsChecked="True" Margin="0,4,0,4"/>
        </WrapPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="btnPause" Content="Pause" IsEnabled="False" MinHeight="36" MinWidth="80"
                  ToolTip="Freezes the encode and lets the PC rest; Resume continues exactly where it stopped. Do not close the window or restart the PC while paused."/>
          <Button x:Name="btnStop" Content="Stop after this file" IsEnabled="False" MinHeight="36"/>
          <Button x:Name="btnAbort" Style="{StaticResource DangerButton}" Content="Abort now" IsEnabled="False" MinHeight="36" MinWidth="100"
                  ToolTip="Stops the encoder at once. A finished video stream is kept for resume; a half-done one is lost."/>
          <Button x:Name="btnStart" Style="{StaticResource AccentButton}" Content="START ENCODING" Margin="0" Padding="22,8" MinHeight="36"/>
        </StackPanel>
      </Grid>
    </Border>

  </Grid>
</Window>
'@

# v7 plan editor: timeline of the adaptive plan, coloured by denoise level
$PlanXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Grain plan" Width="1220" Height="820" MinWidth="980" MinHeight="620" WindowStartupLocation="CenterOwner"
        Background="#000000" Foreground="#D6DAE1" FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True">
  <Window.Resources>
{{RES}}
  </Window.Resources>
  <Grid Margin="16">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0">
      <TextBlock Text="GRAIN PLAN" FontSize="18" FontWeight="Bold" Foreground="#5B9BF0"/>
      <TextBlock x:Name="txtFile" Foreground="#8A919C" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
    </StackPanel>
    <Border Grid.Row="1" Style="{StaticResource Card}" Margin="0,12,0,12" Padding="12,10">
      <StackPanel>
        <DockPanel Margin="0,0,0,6">
          <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" x:Name="spLegend"/>
          <TextBlock Text="TIMELINE  [bar height and colour = denoise level; click a scene, shift-click for a range, drag across to select many]" Style="{StaticResource Head}" Margin="0"/>
        </DockPanel>
        <Border x:Name="bdCanvas" Height="110" Background="#050607" BorderBrush="#1A1E25" BorderThickness="1" CornerRadius="6" ClipToBounds="True">
          <Canvas x:Name="cvTime" Background="Transparent" Cursor="Hand"/>
        </Border>
        <Canvas x:Name="cvTicks" Height="18" Margin="0,2,0,0"/>
        <TextBlock x:Name="txtShare" Foreground="#8A919C" Margin="0,4,0,0" TextWrapping="Wrap"/>
      </StackPanel>
    </Border>
    <Grid Grid.Row="2">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="14"/>
        <ColumnDefinition Width="420"/>
      </Grid.ColumnDefinitions>
      <Border Grid.Column="0" Style="{StaticResource Card}" Padding="8">
        <ListView x:Name="lvSeg" SelectionMode="Extended" Background="Transparent" BorderThickness="0" Foreground="#D6DAE1">
          <ListView.View>
            <GridView>
              <GridViewColumn Header="#" Width="48" DisplayMemberBinding="{Binding N}"/>
              <GridViewColumn Header="START" Width="92" DisplayMemberBinding="{Binding StartText}"/>
              <GridViewColumn Header="END" Width="92" DisplayMemberBinding="{Binding EndText}"/>
              <GridViewColumn Header="LENGTH" Width="74" DisplayMemberBinding="{Binding LenText}"/>
              <GridViewColumn Header="GRAIN" Width="70" DisplayMemberBinding="{Binding NoiseText}"/>
              <GridViewColumn Header="LEVEL" Width="62" DisplayMemberBinding="{Binding Level}"/>
              <GridViewColumn Header="ISO" Width="62" DisplayMemberBinding="{Binding Iso}"/>
              <GridViewColumn Header="" Width="90" DisplayMemberBinding="{Binding Changed}"/>
            </GridView>
          </ListView.View>
        </ListView>
      </Border>
      <Border Grid.Column="2" Style="{StaticResource Card}">
        <StackPanel>
          <TextBlock Style="{StaticResource Head}" Text="FRAME FROM THE MIDDLE OF THE SCENE" Margin="0,0,0,6"/>
          <Border Background="#050607" BorderBrush="#1A1E25" BorderThickness="1" CornerRadius="6" Height="216">
            <Grid>
              <Image x:Name="imgThumb" Stretch="Uniform"/>
              <TextBlock x:Name="txtThumb" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="#3A3F47" Text="Select a scene"/>
            </Grid>
          </Border>
          <TextBlock x:Name="txtSel" TextWrapping="Wrap" Margin="0,8,0,0"/>
          <TextBlock Style="{StaticResource Head}" Text="SET THE SELECTED SCENES TO"/>
          <StackPanel Orientation="Horizontal">
            <TextBlock Text="Level" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0"/>
            <ComboBox x:Name="cbLevel" Width="70" Margin="0,0,14,0"/>
            <TextBlock Text="ISO" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0"/>
            <ComboBox x:Name="cbIso" Width="80" Margin="0,0,14,0"/>
            <Button x:Name="btnApply" Style="{StaticResource AccentButton}" Content="Apply" Margin="0"/>
          </StackPanel>
          <CheckBox x:Name="chkIsoFollow" Content="Grain follows the level  [a stronger level removes more grain, so more is put back]" IsChecked="True" Margin="0,8,0,0"/>
          <TextBlock TextWrapping="Wrap" Foreground="#8A919C" Margin="0,10,0,0"
                     Text="Keys in the list: 0-9 set the level, Ctrl+A selects all. Level 0 is no denoise, 1 the lightest, 9 the strongest. The ISO picks the grain table that is put back on top [at 100%; the item's grain amount scales it]."/>
          <WrapPanel Margin="0,14,0,0">
            <Button x:Name="btnPlus" Content="All one level stronger" Margin="0,0,8,8"/>
            <Button x:Name="btnMinus" Content="All one level lighter" Margin="0,0,8,8"/>
            <Button x:Name="btnRevert" Content="Back to the analysed plan" Margin="0,0,8,8"/>
          </WrapPanel>
        </StackPanel>
      </Border>
    </Grid>
    <DockPanel Grid.Row="3" Margin="0,12,0,0">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="btnPlanClose" Content="Close"/>
        <Button x:Name="btnPlanSave" Style="{StaticResource AccentButton}" Content="Save plan" Margin="0"/>
      </StackPanel>
      <TextBlock x:Name="txtPlanStatus" VerticalAlignment="Center" Foreground="#8A919C" TextWrapping="Wrap"/>
    </DockPanel>
  </Grid>
</Window>
'@

$SettingsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Settings" Width="720" SizeToContent="Height" WindowStartupLocation="CenterOwner"
        Background="#000000" Foreground="#D6DAE1" FontFamily="Segoe UI" FontSize="13" ResizeMode="NoResize" MaxHeight="940">
  <Window.Resources>
{{RES}}
  </Window.Resources>
  <ScrollViewer VerticalScrollBarVisibility="Auto">
  <StackPanel Margin="20">
    <TextBlock Text="APP SETTINGS" FontSize="18" FontWeight="Bold" Foreground="#5B9BF0"/>
    <TextBlock TextWrapping="Wrap" Foreground="#8A919C" Margin="0,4,0,0" Text="For every file. The defaults here also show on the Video, Audio, Subtitles and Output pages and stay the same in both places; changes there are saved at once, changes here with Save."/>
    <TextBlock Style="{StaticResource Head}" Text="PORTABLE PACK  [bin, tables and vs next to this program are used first]"/>
    <TextBlock x:Name="txtPack" TextWrapping="Wrap"/>
    <WrapPanel Margin="0,8,0,0">
      <Button x:Name="btnPack" Content="Build portable pack" Margin="0,0,8,8"/>
      <Button x:Name="btnSvtCheck" Content="Check SVT-AV1 update" Margin="0,0,8,8"/>
      <Button x:Name="btnSvtInstall" Content="Install SVT-AV1 build" Margin="0,0,8,8"/>
      <Button x:Name="btnSvtBack" Content="Roll back SVT-AV1" Margin="0,0,8,8"/>
    </WrapPanel>
    <TextBlock x:Name="hdSvt" Style="{StaticResource Head}" Text="SVTAV1ENCAPP.EXE"/>
    <DockPanel><Button x:Name="btnSvt" DockPanel.Dock="Right" Content="Browse" Margin="8,0,0,0"/><TextBox x:Name="tbSvt"/></DockPanel>
    <TextBlock x:Name="hdTables" Style="{StaticResource Head}" Text="GRAIN TABLES FOLDER"/>
    <DockPanel><Button x:Name="btnTables" DockPanel.Dock="Right" Content="Browse" Margin="8,0,0,0"/><TextBox x:Name="tbTables"/></DockPanel>
    <TextBlock x:Name="hdVs" Style="{StaticResource Head}" Text="VSPIPE.EXE  [VapourSynth - leave as vspipe when it is in PATH]"/>
    <DockPanel><Button x:Name="btnVs" DockPanel.Dock="Right" Content="Browse" Margin="8,0,0,0"/><TextBox x:Name="tbVs"/></DockPanel>
    <WrapPanel Margin="0,10,0,0">
      <Button x:Name="btnCheckVs" Content="Check VapourSynth"/>
      <Button x:Name="btnGpu" Content="Find the fastest GPU"/>
      <Button x:Name="btnHwDec" Content="Test GPU decode" ToolTip="Can the GPU decode the films for VapourSynth instead of the CPU, with the same pictures? Two short test clips are decoded both ways and the CPU work is compared. When it saves CPU, the encodes use it [the CPU then has more room for SVT-AV1]. Takes about half a minute."/>
      <Button x:Name="btnDnSpeed" Content="Test denoise speed" ToolTip="How many frames per second the GPU denoise can feed the encoder, with as many encodes at once as set below. The encode can never be faster than this; the CPU is the other limit. Takes about half a minute."/>
    </WrapPanel>
    <TextBlock x:Name="txtVsResult" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,8,0,0"/>
    <TextBlock Style="{StaticResource Head}" Text="KNLMEANSCL GPU DEVICE  [set by Find the fastest GPU]"/>
    <TextBox x:Name="tbDevice" Width="70" HorizontalAlignment="Left"/>
    <TextBlock Style="{StaticResource Head}" Text="PREFERRED AUDIO LANGUAGE  [eng, rum, jpn, ...]"/>
    <TextBox x:Name="tbLang" Width="90" HorizontalAlignment="Left"/>
    <TextBlock Style="{StaticResource Head}" Text="SECONDS BEFORE A QUESTION CONTINUES BY ITSELF"/>
    <TextBox x:Name="tbWait" Width="90" HorizontalAlignment="Left"/>
    <TextBlock Style="{StaticResource Head}" Text="DEFAULT PROFILE FOR NEW FILES"/>
    <ComboBox x:Name="cbDefProfile"/>
    <TextBlock Style="{StaticResource Head}" Text="EXTRAS"/>
    <CheckBox x:Name="chkQuality" Content="Score the preview samples against the source [VMAF, or SSIM when ffmpeg has no libvmaf]"/>
    <CheckBox x:Name="chkConsole" Content="Run the engine in its own console window instead of showing its output in the main window" Margin="0,8,0,0"/>
    <WrapPanel Margin="0,8,0,0">
      <TextBlock Text="Encodes side by side" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0"/>
      <ComboBox x:Name="cbParallel" Width="260" ToolTip="The film is cut into chunks of about a minute at scene cuts and several chunks are encoded at once, which keeps a big CPU busy. Each needs its own memory [about 2 GB at 1080p, more at 4K] and GPU denoise. Auto starts with the number shown and adds one more while the CPU has room, the GPU is not the limit and there is memory to spare. Needs VapourSynth."/>
    </WrapPanel>
    <WrapPanel Margin="0,8,0,0">
      <TextBlock Text="Decode the source on the GPU" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0"/>
      <ComboBox x:Name="cbHwDec" Width="300" ToolTip="Decided per codec [H.264, HEVC] by Test GPU decode above. Auto: the GPU decodes where the test found it at least 0.7x as fast and a third lighter on the CPU. On: the GPU decodes wherever the test found it works. Off: the CPU decodes, as before."/>
    </WrapPanel>
    <TextBlock x:Name="txtHwDec" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,4,0,0"/>
    <TextBlock Style="{StaticResource Head}" Text="APPEARANCE  [applies at once]"/>
    <WrapPanel>
      <TextBlock Text="UI size" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0"/>
      <ComboBox x:Name="cbScale" Width="210" Margin="0,0,18,6"/>
      <TextBlock Text="Language" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0"/>
      <ComboBox x:Name="cbLang" Width="170" ToolTip="Files in the lang folder. A new language: copy lang\en.txt, see lang\README.txt."/>
    </WrapPanel>
    <TextBlock Style="{StaticResource Head}" Text="DEFAULTS FOR EVERY PROFILE  [crop, audio and output, used when a profile leaves them blank, like the stock ones]"/>
    <WrapPanel>
      <TextBlock Text="Audio" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0" Width="60"/>
      <ComboBox x:Name="cbDefAudFormat" Width="180" Margin="0,0,10,6"/>
      <ComboBox x:Name="cbDefAudCh" Width="220" Margin="0,0,0,6"/>
    </WrapPanel>
    <WrapPanel Margin="0,8,0,0">
      <TextBlock Text="" Width="60" Margin="0,0,8,0"/>
      <CheckBox x:Name="chkDefAudNorm" Content="Even out the loudness  [EBU R128]" VerticalAlignment="Center" Margin="0,0,10,6"/>
      <ComboBox x:Name="cbDefAudLoud" Width="190" Margin="0,0,10,6"/>
      <ComboBox x:Name="cbDefAudDialog" Width="200" Margin="0,0,0,6"/>
    </WrapPanel>
    <WrapPanel Margin="0,8,0,0">
      <TextBlock Text="Crop" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0" Width="60"/>
      <ComboBox x:Name="cbDefCrop" Width="180"/>
    </WrapPanel>
    <DockPanel Margin="0,8,0,0">
      <TextBlock Text="Output" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0" Width="60"/>
      <TextBox x:Name="tbDefOutDir" ToolTip="Folder for finished files. Blank = next to the source."/>
    </DockPanel>
    <DockPanel Margin="0,8,0,0">
      <TextBlock Text="Name" VerticalAlignment="Center" Foreground="#8A919C" Margin="0,0,8,0" Width="60"/>
      <ComboBox x:Name="cbDefOutExists" DockPanel.Dock="Right" Width="190" Margin="8,0,0,0" ToolTip="When the file already exists"/>
      <TextBox x:Name="tbDefOutName" FontFamily="Consolas" ToolTip="{}{name} {res} {grain} {encoder} {crf}"/>
    </DockPanel>
    <TextBlock TextWrapping="Wrap" Foreground="#8A919C" Margin="0,6,0,0"
               Text="Picture tuning [denoise, grain, dark scenes] stays with each profile. These are about the file, so a stock profile gets them too. Files already in the queue keep what they have; Reset this tab picks up the new defaults."/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,20,0,0">
      <Button x:Name="btnCancel" Content="Undo changes"/>
      <Button x:Name="btnSave" Style="{StaticResource AccentButton}" Content="Save" Margin="0"/>
    </StackPanel>
  </StackPanel>
  </ScrollViewer>
</Window>
'@

# Graphite theme: every window is written in the original OLED colours, swapped for these when it loads.
$ThemeMaps = @{
    graphite = [ordered]@{
        '#000000' = '#17191C'; '#0B0D10' = '#1F2125'; '#14171C' = '#282B30'; '#232830' = '#363A41'
        '#D6DAE1' = '#E6E8EB'; '#8A919C' = '#A7ACB5'; '#1F5FBF' = '#525D6C'; '#2B74E0' = '#667386'
        '#5B9BF0' = '#B4BDC9'; '#12284A' = '#36404D'; '#1A1F27' = '#2D3137'; '#050607' = '#141619'
        '#07080A' = '#1B1D21'; '#1A1E25' = '#2E3238'; '#6E7580' = '#959BA4'; '#3A3F47' = '#4D525A'
        '#262B33' = '#3C4048'; '#3A414C' = '#545A63'; '#B9BFC9' = '#C3C6CC'; '#E8EEF8' = '#F0F1F3'
    }
}
$script:UiTheme = 'graphite'
$script:UiScale = 1.0
$script:UiScaleMode = 'fixed'

function Theme-Hex([string]$hex) {
    $map = $ThemeMaps[[string]$script:UiTheme]
    if ($null -ne $map -and $map.Contains($hex.ToUpperInvariant())) { return $map[$hex.ToUpperInvariant()] }
    return $hex
}

# ---- languages ----
# lang\en.txt lists every window text as "key = text". Another file [ro.txt, es.txt...] gives the same keys
# in its language; a key it leaves out stays English. Texts are matched by their English wording, so the
# code only ever deals with English. Engine output and logs always stay English [for bug reports].
$script:Tr = $null

function Read-LangFile([string]$path) {
    $d = [ordered]@{}
    if (-not (Test-Path -LiteralPath $path)) { return $d }
    foreach ($ln in [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)) {
        $l = $ln.TrimStart()
        if ($l -eq '' -or $l.StartsWith('#')) { continue }
        $i = $l.IndexOf(' = ')
        if ($i -lt 1) { continue }
        $d[$l.Substring(0, $i).Trim()] = $l.Substring($i + 3).Replace('\n', "`n")
    }
    return $d
}

function Get-Languages {
    $out = New-Object System.Collections.ArrayList
    $dir = Join-Path $AppRoot 'lang'
    if (Test-Path -LiteralPath $dir) {
        foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.txt' | Where-Object { $_.Name -ne 'README.txt' } | Sort-Object Name)) {
            $name = $f.BaseName
            foreach ($ln in [System.IO.File]::ReadAllLines($f.FullName, [System.Text.Encoding]::UTF8)) {
                if ($ln -match '^\s*language\.name\s*=\s*(.+)$') { $name = $Matches[1].Trim(); break }
            }
            [void]$out.Add(@($f.BaseName, $name))
        }
    }
    if ($out.Count -eq 0) { [void]$out.Add(@('en', 'English')) }
    return , $out
}

function Load-Language([string]$code) {
    $script:Tr = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([System.StringComparer]::Ordinal)
    if ($code -eq '' -or $code -eq 'en') { return }
    $en = Read-LangFile (Join-Path $AppRoot 'lang\en.txt')
    $tr = Read-LangFile (Join-Path $AppRoot ('lang\' + $code + '.txt'))
    foreach ($k in $en.Keys) {
        if ($k.StartsWith('language.')) { continue }
        if ($tr.Contains($k) -and ([string]$tr[$k]).Trim() -ne '' -and -not $script:Tr.ContainsKey($en[$k])) { $script:Tr[$en[$k]] = [string]$tr[$k] }
    }
}

# The text in the chosen language [the English text when there is no translation]
function T([string]$s) {
    if ($null -ne $script:Tr -and $null -ne $s -and $script:Tr.ContainsKey($s)) { return $script:Tr[$s] }
    return $s
}

function Translate-Xaml([string]$t) {
    if ($null -eq $script:Tr -or $script:Tr.Count -eq 0) { return $t }
    $ev = [System.Text.RegularExpressions.MatchEvaluator] {
        param($m)
        $v = [System.Net.WebUtility]::HtmlDecode($m.Groups[2].Value)
        if ($v.StartsWith('{}')) { $v = $v.Substring(2) }
        if (-not $script:Tr.ContainsKey($v)) { return $m.Value }
        $enc = [System.Security.SecurityElement]::Escape($script:Tr[$v]).Replace("`n", '&#10;')
        if ($enc.StartsWith('{')) { $enc = '{}' + $enc }
        return ($m.Groups[1].Value + '="' + $enc + '"')
    }
    return [regex]::Replace($t, '\b(Text|Content|ToolTip|Header|Title|Description)="([^"]*)"', $ev)
}

function Load-Xaml([string]$x) {
    $t = Translate-Xaml ($x.Replace('{{RES}}', $GuiResources))
    $map = $ThemeMaps[[string]$script:UiTheme]
    if ($null -ne $map) { foreach ($k in $map.Keys) { $t = $t.Replace($k, $map[$k]) } }
    $xml = [xml]$t
    $reader = New-Object System.Xml.XmlNodeReader $xml
    $w = [Windows.Markup.XamlReader]::Load($reader)
    # the corner between two scrollbars uses the Windows control colour [white]: make it dark
    try {
        $corner = '#0B0D10'
        if ($null -ne $map -and $map.Contains('#0B0D10')) { $corner = $map['#0B0D10'] }
        $cb = New-Object System.Windows.Media.SolidColorBrush([System.Windows.Media.Color][System.Windows.Media.ColorConverter]::ConvertFromString($corner))
        # .BaseObject: hand WPF the brush itself, not PowerShell's wrapper around it
        $w.Resources.Add([System.Windows.SystemColors]::ControlBrushKey, $cb.psobject.BaseObject)
    }
    catch { }
    if ($null -ne $script:AppIcon -and $w -is [System.Windows.Window]) { try { $w.Icon = $script:AppIcon } catch { } }
    # UI size: everything inside the window is scaled; the window grows with it [within the screen]
    $sc = [double]$script:UiScale
    if ([math]::Abs($sc - 1.0) -gt 0.01 -and $w -is [System.Windows.Window]) {
        if ($w.Content -is [System.Windows.FrameworkElement]) { $w.Content.LayoutTransform = New-Object System.Windows.Media.ScaleTransform($sc, $sc) }
        $w.UseLayoutRounding = $false
        $wa = [System.Windows.SystemParameters]::WorkArea
        if (-not [double]::IsNaN($w.Width)) { $w.Width = [math]::Min($wa.Width, $w.Width * $sc) }
        if ($w.SizeToContent -eq 'Manual' -and -not [double]::IsNaN($w.Height)) { $w.Height = [math]::Min($wa.Height, $w.Height * $sc) }
        if ($w.MinWidth -gt 0) { $w.MinWidth = [math]::Min($wa.Width, $w.MinWidth * $sc) }
        if ($w.MinHeight -gt 0) { $w.MinHeight = [math]::Min($wa.Height, $w.MinHeight * $sc) }
        if (-not [double]::IsInfinity($w.MaxHeight)) { $w.MaxHeight = $w.MaxHeight * $sc }
    }
    # 1.2.1: no window grows past the screen [with a big UI size the update question did, and its buttons
    # were out of reach]; what does not fit scrolls inside it
    if ($w -is [System.Windows.Window]) {
        $wa2 = [System.Windows.SystemParameters]::WorkArea
        $w.MaxHeight = [math]::Min($w.MaxHeight, $wa2.Height)
        $w.MaxWidth = [math]::Min($w.MaxWidth, $wa2.Width)
    }
    return $w
}

function Gui-Pump {
    $G.Win.Dispatcher.Invoke([action] { }, [System.Windows.Threading.DispatcherPriority]::Background)
}

# Themed message and question box [the Windows one is always light grey]
$AskXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="RazAV1" Width="520" MinWidth="360" MinHeight="180" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="CanResizeWithGrip"
        Background="#000000" Foreground="#D6DAE1" FontFamily="Segoe UI" FontSize="13" ShowInTaskbar="False" UseLayoutRounding="True">
  <Window.Resources>
{{RES}}
  </Window.Resources>
  <Border Style="{StaticResource Card}" Margin="12">
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <TextBlock x:Name="txtAskTitle" Grid.Row="0" FontSize="15" FontWeight="SemiBold" Foreground="#5B9BF0" Margin="0,0,0,8"/>
      <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <TextBlock x:Name="txtAskText" TextWrapping="Wrap" LineHeight="19" Margin="0,0,6,0"/>
      </ScrollViewer>
      <TextBox x:Name="tbAsk" Grid.Row="2" Margin="0,12,0,0" Visibility="Collapsed"/>
      <WrapPanel x:Name="wpAsk" Grid.Row="3" HorizontalAlignment="Right" Margin="0,16,0,0"/>
    </Grid>
  </Border>
</Window>
'@

# 1.2.0: Add file... on the Subtitles page: confirm the language, SDH and forced of a subtitle file
$AddSubXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Add a subtitle file" Width="520" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#000000" Foreground="#D6DAE1" FontFamily="Segoe UI" FontSize="13" ShowInTaskbar="False" UseLayoutRounding="True">
  <Window.Resources>
{{RES}}
  </Window.Resources>
  <Border Style="{StaticResource Card}" Margin="12">
    <StackPanel>
      <TextBlock Text="Add a subtitle file" FontSize="15" FontWeight="SemiBold" Foreground="#5B9BF0" Margin="0,0,0,8"/>
      <TextBlock x:Name="txtAddSubFile" TextWrapping="Wrap" Margin="0,0,0,10"/>
      <TextBlock Style="{StaticResource Head}" Text="SUBTITLE LANGUAGE"/>
      <ComboBox x:Name="cbAddSubLang" Margin="0,0,0,10"/>
      <CheckBox x:Name="chkAddSubSdh" Content="For the hard of hearing [SDH: sounds and speakers in brackets]" Margin="0,0,0,6"/>
      <CheckBox x:Name="chkAddSubForced" Content="Forced [only the foreign-language parts]" Margin="0,0,0,6"/>
      <TextBlock x:Name="txtAddSubGuess" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,4,0,0"/>
      <WrapPanel HorizontalAlignment="Right" Margin="0,16,0,0">
        <Button x:Name="btnAddSubOk" Content="Add" Style="{StaticResource AccentButton}" IsDefault="True" Margin="8,0,0,0"/>
        <Button x:Name="btnAddSubCancel" Content="Cancel" IsCancel="True" Margin="8,0,0,0"/>
      </WrapPanel>
    </StackPanel>
  </Border>
</Window>
'@

# rc10: the result of Test OCR on this track
$OcrTestXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Test OCR" Width="1180" Height="680" WindowStartupLocation="CenterOwner"
        Background="#000000" Foreground="#D6DAE1" FontFamily="Segoe UI" FontSize="13" ShowInTaskbar="False" UseLayoutRounding="True">
  <Window.Resources>
{{RES}}
    <Style x:Key="OcrHead" TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#0B0D10"/>
      <Setter Property="Foreground" Value="#8A919C"/>
      <Setter Property="Padding" Value="6,4"/>
      <Setter Property="BorderBrush" Value="#1A1E25"/>
      <Setter Property="BorderThickness" Value="0,0,1,1"/>
    </Style>
    <Style x:Key="OcrWrap" TargetType="TextBlock">
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="Margin" Value="6,3"/>
    </Style>
  </Window.Resources>
  <Border Style="{StaticResource Card}" Margin="12">
    <DockPanel>
      <TextBlock x:Name="txtOcrTitle" DockPanel.Dock="Top" Text="Test OCR: the first subtitles of the track, as read and as fixed" FontSize="15" FontWeight="SemiBold" Foreground="#5B9BF0" Margin="0,0,0,6"/>
      <TextBlock x:Name="txtOcrHead" DockPanel.Dock="Top" TextWrapping="Wrap" Foreground="#D6DAE1" Margin="0,0,0,6"/>
      <DockPanel DockPanel.Dock="Top" Margin="0,0,0,6" LastChildFill="False">
        <CheckBox x:Name="chkOcrChanged" Content="Only the lines that were changed or marked" VerticalAlignment="Center"/>
        <Button x:Name="btnOcrHist" DockPanel.Dock="Right" Content="OCR history..." Padding="10,3" Margin="6,0,0,0"
                ToolTip="The reads kept from comparisons with a reference SRT, for every language: how many lines and words each read got wrong, the most common mistakes and the fixes learned from them."/>
        <Button x:Name="btnOcrRef" DockPanel.Dock="Right" Content="Compare with a reference SRT..." Padding="10,3"
                ToolTip="Pick an SRT you trust for the same film [a retail or hand-corrected one]. Each line is matched by its time and the window shows how many lines each read got wrong, with the word and letter error rates, and the reference beside the lines."/>
      </DockPanel>
      <TextBlock x:Name="txtOcrRef" DockPanel.Dock="Top" TextWrapping="Wrap" Foreground="#E8C06A" Margin="0,0,0,6" Visibility="Collapsed"/>
      <TextBlock DockPanel.Dock="Bottom" TextWrapping="Wrap" Foreground="#8A919C" Margin="0,8,0,0"
                 Text="Lines marked [?] have words that are not in the dictionary, odd characters or brackets that do not pair up, and are worth a look. [AI ...] shows where the AI read was used, or why not. The whole track is read the same way during the encode or with Read to SRT now."/>
      <Grid>
        <DataGrid x:Name="dgOcr" AutoGenerateColumns="False" IsReadOnly="True" HeadersVisibility="Column" CanUserAddRows="False"
                  Background="#050607" RowBackground="#050607" AlternatingRowBackground="#0B0D10" Foreground="#D6DAE1"
                  BorderBrush="#1A1E25" GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#1A1E25"
                  ColumnHeaderStyle="{StaticResource OcrHead}" SelectionMode="Extended" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
          <DataGrid.RowStyle>
            <Style TargetType="DataGridRow">
              <Style.Triggers>
                <DataTrigger Binding="{Binding Changed}" Value="True"><Setter Property="Foreground" Value="#E8C06A"/></DataTrigger>
                <DataTrigger Binding="{Binding Diff}" Value="True"><Setter Property="Foreground" Value="#F08A7A"/></DataTrigger>
              </Style.Triggers>
            </Style>
          </DataGrid.RowStyle>
          <DataGrid.Columns>
            <DataGridTextColumn Header="Time" Binding="{Binding Time}" Width="96" ElementStyle="{StaticResource OcrWrap}"/>
            <DataGridTextColumn Header="Windows OCR read" Binding="{Binding Raw}" Width="*" ElementStyle="{StaticResource OcrWrap}"/>
            <DataGridTextColumn Header="Fixed, without AI" Binding="{Binding Fixed}" Width="*" ElementStyle="{StaticResource OcrWrap}"/>
            <DataGridTextColumn Header="With AI [what goes in the SRT]" Binding="{Binding Ai}" Width="*" ElementStyle="{StaticResource OcrWrap}"/>
            <DataGridTextColumn Header="Reference" Binding="{Binding Ref}" Width="*" ElementStyle="{StaticResource OcrWrap}" Visibility="Collapsed"/>
            <DataGridTextColumn Header="Note" Binding="{Binding Note}" Width="0.6*" ElementStyle="{StaticResource OcrWrap}"/>
            <DataGridTextColumn Header="What changed it" Binding="{Binding Steps}" Width="0.8*" ElementStyle="{StaticResource OcrWrap}"/>
          </DataGrid.Columns>
        </DataGrid>
        <TextBox x:Name="tbOcrTest" IsReadOnly="True" FontFamily="Consolas" FontSize="12" TextWrapping="Wrap" Visibility="Collapsed"
                 VerticalScrollBarVisibility="Auto" Background="#050607" BorderBrush="#1A1E25"/>
      </Grid>
    </DockPanel>
  </Border>
</Window>
'@

function Test-SubOcr {
    $sel = @($G.lvQueue.SelectedItems)
    if ($sel.Count -ne 1) { return }
    $it = $sel[0]
    if ($G.lbSubs.SelectedIndex -lt 0) { Gui-Msg 'Select a subtitle track in the list first.'; return }
    $k = [int]$G.SubRows[$G.lbSubs.SelectedIndex]
    $t = $null
    foreach ($x in $it.SubTracks) { if ($x.Index -eq $k) { $t = $x } }
    if ($null -eq $t) { return }
    if ([string]$t.Display -notmatch 'hdmv_pgs_subtitle') { Gui-Msg 'This track is already text, or not a Blu-ray picture subtitle [PGS], so there is nothing to read.'; return }
    $dir = Join-Path $env:TEMP ('razav1_ocrtest_' + $PID)
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $psExe = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    $psi.Arguments = (@('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $AppRoot 'av1_helper.ps1'), '-Mode', 'ocr', '-Source', [string]$it.Path, '-OcrTracks', ([string]$k + ':' + [string]$t.Lang), '-OcrDir', $dir, '-OcrTest', '1', '-OcrAi', (Get-OcrAiFlag), '-OcrFixes', (Get-Choice 'ocr_fixes' ([string]$it.OcrFixes)), '-OcrWords', (Get-Choice 'ocr_words' ([string]$it.OcrWords)), '-OcrInk', (Get-Choice 'ocr_ink' ([string]$it.OcrInk)), '-OcrTess', (Get-OcrTessFlag), '-OcrHeavy', (Get-OcrHeavyFlag)) | ForEach-Object { Quote-Arg $_ }) -join ' '
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardOutput = $true
    $old = $G.btnSubOcrTest.Content
    $G.btnSubOcrTest.IsEnabled = $false
    $G.btnSubOcrTest.Content = (T 'Reading...')
    $text = ''
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
        $errTask = $p.StandardError.ReadToEndAsync()
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        Start-OcrLog (T 'Starting...')
        # [rc15: the heavier AI loads a model of several GB first]
        $limit = 300; if ((Get-OcrHeavyFlag) -eq '1') { $limit = 900 }
        while (-not $p.HasExited) {
            Wait-Ui 100
            Update-OcrLog $dir
            if ($sw.Elapsed.TotalSeconds -gt $limit) { try { & taskkill.exe /T /F /PID $p.Id 2>&1 | Out-Null } catch { }; break }
        }
        Update-OcrLog $dir
        $tf = Join-Path $dir ('test_' + $k + '.txt')
        $sf = Join-Path $dir ('sub_' + $k + '.txt')
        if (Test-Path -LiteralPath $tf) { $text = [System.IO.File]::ReadAllText($tf) }
        elseif (Test-Path -LiteralPath $sf) { $text = ([System.IO.File]::ReadAllText($sf)).Replace('FAIL|', (T 'The track could not be read:') + ' ') }
        else {
            $e = ''
            try { $e = [string]$errTask.Result } catch { }
            $text = (T 'The OCR test did not run.') + "`r`n`r`n" + $e
        }
    }
    catch { $text = (T 'The OCR test did not run.') + ' ' + $_.Exception.Message }
    finally {
        $G.btnSubOcrTest.Content = $old
        $G.btnSubOcrTest.IsEnabled = $true
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    Show-OcrTable $text '' (Get-OcrInfo $it $t 'test')
}

# rc13: the lines of an OCR run side by side [time, as read, fixed, with the AI, note], or its plain text
function Show-OcrTable([string]$text, [string]$title, $info = $null) {
    $w = Load-Xaml $OcrTestXaml
    $owner = Get-TopWindow
    try { if ($null -ne $owner -and $owner.IsVisible) { $w.Owner = $owner } else { $w.WindowStartupLocation = 'CenterScreen' } } catch { }
    # rc11: the rows side by side [time, as read, as fixed, note], or the plain text when the test did not run
    $head = New-Object System.Collections.Generic.List[string]
    $rows = New-Object System.Collections.ArrayList
    $inRows = $false
    $anyAi = $false
    foreach ($ln in ($text -split "`r?`n")) {
        if ($ln -eq '#ROWS') { $inRows = $true; continue }
        if (-not $inRows) { if ($ln.Trim() -ne '') { $head.Add($ln) }; continue }
        $c = $ln.Split("`t")
        if ($c.Count -lt 5) { continue }
        $chg = (($c[1] -cne $c[2]) -or ($c[3] -ne '' -and $c[3] -cne $c[2]) -or $c[4] -ne '')
        if ($c[3] -ne '') { $anyAi = $true }
        # 1.2.0: the sixth column says which step changed which words [older test files have none]
        $steps = ''; if ($c.Count -ge 6) { $steps = $c[5] }
        [void]$rows.Add((New-Object PSObject -Property @{ Time = $c[0]; Raw = $c[1]; Fixed = $c[2]; Ai = $c[3]; Note = $c[4]; Steps = $steps; Changed = $chg; Ref = ''; Diff = $false }))
    }
    $dg = $w.FindName('dgOcr')
    if ($title -ne '') { $w.FindName('txtOcrTitle').Text = $title; $w.Title = $title }
    if ($inRows) {
        $w.FindName('txtOcrHead').Text = ($head -join "`r`n")
        # without the AI there is no AI column, and the fixed read is what goes in the SRT
        if (-not $anyAi) { $dg.Columns[3].Visibility = 'Collapsed'; $dg.Columns[2].Header = (T 'Fixed [what goes in the SRT]') }
        $all = @($rows.ToArray())
        $dg.ItemsSource = $all
        $chk = $w.FindName('chkOcrChanged')
        $chk.Tag = @{ All = $all; Mode = 'changed' }
        $chk.Add_Click({ param($sd, $e)
                $tg = $sd.Tag
                $list = @($tg.All)
                if ([bool]$sd.IsChecked) {
                    if ($tg.Mode -eq 'ref') { $list = @($list | Where-Object { $_.Diff }) } else { $list = @($list | Where-Object { $_.Changed }) }
                }
                $dgw = [System.Windows.Window]::GetWindow($sd).FindName('dgOcr')
                $dgw.ItemsSource = $list
            })
        # rc13: the lines against an SRT the user trusts [error rates for each column]
        $bref = $w.FindName('btnOcrRef')
        $bref.Tag = @{ All = $all; AnyAi = $anyAi; Info = $info }
        $bref.Add_Click({ param($sd, $e)
                $win = [System.Windows.Window]::GetWindow($sd)
                $d = New-Object Microsoft.Win32.OpenFileDialog
                $d.Filter = 'SRT|*.srt|All files|*.*'
                $d.Title = (T 'Compare with a reference SRT...')
                if (-not $d.ShowDialog($win)) { return }
                try { $sum = Compare-OcrReference @($sd.Tag.All) ([string]$d.FileName) ([bool]$sd.Tag.AnyAi) }
                catch { Gui-Msg ((T 'The reference SRT could not be read:') + ' ' + $_.Exception.Message); return }
                # rc6: kept in the OCR history when the film has it switched on
                $inf = $sd.Tag.Info
                if ($null -ne $inf -and [string]$inf.Learn -eq '1') {
                    try { $sum += "`r`n" + (Save-OcrHistory @($sd.Tag.All) $inf) }
                    catch { $sum += "`r`n" + (T 'The OCR history could not be saved:') + ' ' + $_.Exception.Message }
                }
                $tb = $win.FindName('txtOcrRef'); $tb.Text = $sum; $tb.Visibility = 'Visible'
                $dgw = $win.FindName('dgOcr')
                $dgw.Columns[4].Visibility = 'Visible'
                $ck = $win.FindName('chkOcrChanged')
                $ck.Tag.Mode = 'ref'
                $ck.Content = (T 'Only the lines that differ from the reference')
                $list = @($sd.Tag.All)
                if ([bool]$ck.IsChecked) { $list = @($list | Where-Object { $_.Diff }) }
                $dgw.ItemsSource = $null
                $dgw.ItemsSource = $list
            })
    }
    else {
        $dg.Visibility = 'Collapsed'
        $w.FindName('chkOcrChanged').Visibility = 'Collapsed'
        $w.FindName('btnOcrRef').Visibility = 'Collapsed'
        $w.FindName('btnOcrHist').Visibility = 'Collapsed'
        $tb = $w.FindName('tbOcrTest')
        $tb.Visibility = 'Visible'
        $tb.Text = $text
    }
    if ($inRows) { $w.FindName('btnOcrHist').Add_Click({ Show-OcrHistory }) }
    [void]$w.ShowDialog()
}

# rc6: what the OCR window needs to keep a comparison in the OCR history
function Get-OcrInfo($it, $t, [string]$kind) {
    return @{ Lang = [string]$t.Lang; Film = [string]$it.Path; Track = [string]$t.Index; Kind = $kind; Learn = (Get-Choice 'ocr_learn' ([string]$it.OcrLearn)); FixesOn = (Get-Choice 'ocr_fixes' ([string]$it.OcrFixes)) }
}

# ---- rc13: an OCR read against a reference SRT [the same film, a text the user trusts] ----
$OcrCompareSource = @'
using System;
public static class OcrCompare
{
    static int Dist<T>(T[] a, T[] b) where T : IEquatable<T>
    {
        int[] prev = new int[b.Length + 1], cur = new int[b.Length + 1];
        for (int j = 0; j <= b.Length; j++) prev[j] = j;
        for (int i = 1; i <= a.Length; i++)
        {
            cur[0] = i;
            for (int j = 1; j <= b.Length; j++)
            {
                int d = a[i - 1].Equals(b[j - 1]) ? 0 : 1;
                cur[j] = Math.Min(Math.Min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + d);
            }
            int[] t = prev; prev = cur; cur = t;
        }
        return prev[b.Length];
    }
    public static int Letters(string a, string b) { return Dist((a ?? "").ToCharArray(), (b ?? "").ToCharArray()); }
    public static string[] Words(string a) { return (a ?? "").Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries); }
    public static int WordDist(string a, string b) { return Dist(Words(a), Words(b)); }
    // 1.2.1-rc6: the words of two lines lined up, as M [same], C [only the case differs], S [our word, theirs],
    // D [ours only] and I [theirs only], for the OCR history. Words are letters and digits [punctuation is left
    // out], cut as the OCR's learned fixes cut them.
    public static string[] Toks(string a)
    {
        var ms = System.Text.RegularExpressions.Regex.Matches(a ?? "", @"(?<![\p{L}\p{N}])[\p{L}\p{N}][\p{L}\p{N}'\u2019]*");
        var r = new string[ms.Count];
        // rc9: quotes written as two apostrophes [''Bond''] are not part of the word; "dracu'" keeps its one
        for (int i = 0; i < ms.Count; i++)
        {
            string w = ms[i].Value;
            if (w.EndsWith("''") || w.EndsWith("\u2019\u2019")) w = w.TrimEnd('\'', '\u2019');
            r[i] = w;
        }
        return r;
    }
    public static string[] Align(string a, string b)
    {
        string[] x = Toks(a), y = Toks(b);
        int n = x.Length, m = y.Length;
        int[,] d = new int[n + 1, m + 1];
        for (int i = 0; i <= n; i++) d[i, 0] = 2 * i;
        for (int j = 0; j <= m; j++) d[0, j] = 2 * j;
        for (int i = 1; i <= n; i++)
            for (int j = 1; j <= m; j++)
            {
                int c = string.Equals(x[i - 1], y[j - 1], StringComparison.Ordinal) ? 0 : (string.Equals(x[i - 1], y[j - 1], StringComparison.OrdinalIgnoreCase) ? 1 : 2);
                d[i, j] = Math.Min(Math.Min(d[i - 1, j] + 2, d[i, j - 1] + 2), d[i - 1, j - 1] + c);
            }
        var ops = new System.Collections.Generic.List<string>();
        int p = n, q = m;
        while (p > 0 || q > 0)
        {
            if (p > 0 && q > 0)
            {
                int c = string.Equals(x[p - 1], y[q - 1], StringComparison.Ordinal) ? 0 : (string.Equals(x[p - 1], y[q - 1], StringComparison.OrdinalIgnoreCase) ? 1 : 2);
                if (d[p, q] == d[p - 1, q - 1] + c)
                {
                    ops.Add((c == 0 ? "M\t" + x[p - 1] : (c == 1 ? "C\t" : "S\t") + x[p - 1] + "\t" + y[q - 1]));
                    p--; q--; continue;
                }
            }
            if (p > 0 && d[p, q] == d[p - 1, q] + 2) { ops.Add("D\t" + x[p - 1]); p--; }
            else { ops.Add("I\t" + y[q - 1]); q--; }
        }
        ops.Reverse();
        return ops.ToArray();
    }
}
'@

# One line of text as it is compared: no tags, one line, the usual quotes and dots, single spaces
function Get-CompareText([string]$t) {
    $t = [regex]::Replace($t, '<[^>]+>', '')
    $t = [regex]::Replace($t, '\{[^}]*\}', '')
    $t = $t.Replace(' / ', ' ').Replace([string][char]0x2019, "'").Replace([string][char]0x2018, "'").Replace([string][char]0x201C, '"').Replace([string][char]0x201D, '"').Replace([string][char]0x2026, '...')
    return ([regex]::Replace($t, '\s+', ' ')).Trim()
}

function Get-SrtMs($m, [int]$g) {
    return ([long]$m.Groups[$g].Value * 3600000L) + ([long]$m.Groups[$g + 1].Value * 60000L) + ([long]$m.Groups[$g + 2].Value * 1000L) + [long]($m.Groups[$g + 3].Value.PadRight(3, '0').Substring(0, 3))
}

function Read-SrtFile([string]$path) {
    # rc13: in any encoding [an old reference file in Windows-1250 compares right too]
    $raw = [string](Get-SubTextFix $path 'und').Text
    $out = New-Object System.Collections.ArrayList
    foreach ($blk in [regex]::Split(($raw -replace "`r", ''), "`n[ `t]*`n")) {
        $ls = @($blk -split "`n" | Where-Object { $_.Trim() -ne '' })
        $ti = -1
        for ($i = 0; $i -lt $ls.Count; $i++) { if ($ls[$i] -match '-->') { $ti = $i; break } }
        if ($ti -lt 0) { continue }
        $m = [regex]::Match($ls[$ti], '(\d+):(\d+):(\d+)[,\.](\d+)\s*-->\s*(\d+):(\d+):(\d+)[,\.](\d+)')
        if (-not $m.Success) { continue }
        $txt = ''
        if ($ti -lt $ls.Count - 1) { $txt = (@($ls[($ti + 1)..($ls.Count - 1)]) -join ' ') }
        [void]$out.Add(@{ S = (Get-SrtMs $m 1); E = (Get-SrtMs $m 5); Text = (Get-CompareText $txt); Used = $false })
    }
    return $out.ToArray()
}

# The rows of the OCR window against the reference: each row takes the reference line that starts nearest
# its own start [within a second]. Fills Ref and Diff on the rows, returns the summary text.
function Compare-OcrReference($rows, [string]$path, [bool]$anyAi) {
    Add-CachedType 'OcrCompare' $OcrCompareSource
    $ref = @(Read-SrtFile $path)
    if ($ref.Count -eq 0) { throw (T 'No subtitles found in that file.') }
    $cols = @(@('Raw', (T 'As read')), @('Fixed', (T 'Fixed, without AI')))
    if ($anyAi) { $cols += , @('Ai', (T 'With AI')) }
    $srtCol = 'Fixed'; if ($anyAi) { $srtCol = 'Ai' }
    $stat = @{}
    foreach ($c in $cols) { $stat[$c[0]] = @{ Lines = 0; WordErr = 0; LetterErr = 0; WordErrNc = 0; CaseOnly = 0 } }
    $refWords = 0; $refLetters = 0; $matched = 0
    $t0 = [long]::MaxValue; $t1 = 0L
    foreach ($r in $rows) {
        $mt = [regex]::Match([string]$r.Time, '(\d+):(\d+):(\d+)[,\.](\d+)')
        if (-not $mt.Success) { continue }
        $t = Get-SrtMs $mt 1
        if ($t -lt $t0) { $t0 = $t }; if ($t -gt $t1) { $t1 = $t }
        $best = $null; $bd = 1001L
        foreach ($e in $ref) { $d = [math]::Abs([long]$e.S - $t); if ($d -lt $bd) { $bd = $d; $best = $e } }
        $rt = ''
        if ($null -ne $best) { $rt = [string]$best.Text; $best.Used = $true; $matched++ }
        $r.Ref = $rt
        $refWords += ([OcrCompare]::Words($rt)).Length; $refLetters += $rt.Length
        foreach ($c in $cols) {
            $ot = Get-CompareText ([string]$r.($c[0]))
            if ($ot -cne $rt) { $stat[$c[0]].Lines++; if ($ot.ToLowerInvariant() -ceq $rt.ToLowerInvariant()) { $stat[$c[0]].CaseOnly++ } }
            $stat[$c[0]].WordErr += [OcrCompare]::WordDist($ot, $rt)
            $stat[$c[0]].WordErrNc += [OcrCompare]::WordDist($ot.ToLowerInvariant(), $rt.ToLowerInvariant())
            $stat[$c[0]].LetterErr += [OcrCompare]::Letters($ot, $rt)
        }
        $r.Diff = ((Get-CompareText ([string]$r.$srtCol)) -cne $rt)
    }
    # reference lines in the same stretch of the film that none of ours matched: read by nobody
    $missed = 0; $repeats = 0
    for ($ri = 0; $ri -lt $ref.Count; $ri++) {
        $e = $ref[$ri]
        if ($e.Used -or [long]$e.S -lt $t0 - 2000 -or [long]$e.S -gt $t1 + 5000) { continue }
        # rc13: the same words straight after the line before [the disc shows one line twice in a row; our
        # read keeps it once, over both]: not missed
        if ($ri -gt 0 -and [bool]$ref[$ri - 1].Used -and [string]$ref[$ri - 1].Text -ceq [string]$e.Text -and [long]$e.S - [long]$ref[$ri - 1].E -le 1000) { $e.Used = $true; $repeats++; continue }
        $missed++
        $n = ([OcrCompare]::Words([string]$e.Text)).Length
        $refWords += $n; $refLetters += ([string]$e.Text).Length
        foreach ($c in $cols) { $stat[$c[0]].Lines++; $stat[$c[0]].WordErr += $n; $stat[$c[0]].WordErrNc += $n; $stat[$c[0]].LetterErr += ([string]$e.Text).Length }
    }
    $total = @($rows).Count + $missed
    $out = @(((T 'Reference {0}: {1} of our {2} lines matched by time, {3} reference lines in the same stretch with no line of ours.') -f [System.IO.Path]::GetFileName($path), $matched, @($rows).Count, $missed))
    if ($repeats -gt 0) { $out += ((T '{0} reference lines repeat the line before them straight away; our read shows those once, so they are not counted as missed.') -f $repeats) }
    foreach ($c in $cols) {
        $st = $stat[$c[0]]
        $pl = 0.0; if ($total -gt 0) { $pl = 100.0 * $st.Lines / $total }
        $pw = 0.0; if ($refWords -gt 0) { $pw = 100.0 * $st.WordErr / $refWords }
        $pc = 0.0; if ($refLetters -gt 0) { $pc = 100.0 * $st.LetterErr / $refLetters }
        $out += ((T '{0}: {1} lines differ [{2:0.0}%], word error rate {3:0.00}%, letter error rate {4:0.00}%.') -f $c[1], $st.Lines, $pl, $pw, $pc)
    }
    $out += (T 'Line breaks, tags and curly quotes are not counted. A line can differ only in punctuation or in how the reference itself was written.')
    # rc6: kept for the OCR history
    $script:OcrLastCompare = @{ Stat = $stat; Total = $total; RefWords = $refWords; Matched = $matched; Missed = $missed; AnyAi = $anyAi }
    return ($out -join "`r`n")
}

# ---- 1.2.1-rc6: the OCR history [ocr_learn\<language>]: every run compared with a reference SRT ----
#   history.tsv     one line for each run, kept for good [how many lines and words each read got wrong]
#   tracks\*.tsv    the words of the last 50 tracks: those read right [ok] and every word read wrong with the
#                   right one [p]; a new read of the same film and track takes the place of the old one
#   fixes.tsv       the learned fixes: a word read wrong in two films or more, the same way at least 4 times
#                   in 5, and never right as read; dropped when it is later read right or the fix makes a word
#                   wrong. The OCR uses them when "Use learned OCR fixes" is on.
$OcrDbTracks = 50
$OcrDbEnc = New-Object System.Text.UTF8Encoding($false)

function Save-OcrHistory($rows, $info) {
    Add-CachedType 'OcrCompare' $OcrCompareSource
    $lc = $script:OcrLastCompare
    if ($null -eq $lc) { return '' }
    $dir = Get-OcrDbDir ([string]$info.Lang)
    $tdir = Join-Path $dir 'tracks'
    New-Item -ItemType Directory -Force -Path $tdir | Out-Null
    $film = [System.IO.Path]::GetFileNameWithoutExtension([string]$info.Film)
    $track = [string]$info.Track
    $kind = [string]$info.Kind
    $now = Get-Date
    $ok = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $pairs = New-Object System.Collections.Generic.List[string]
    $rFix = 0; $rBroke = 0; $aFix = 0; $aBroke = 0
    $brokeBy = @{}
    $useAi = [bool]$lc.AnyAi
    foreach ($r in $rows) {
        $rt = [string]$r.Ref
        if ($rt -eq '') { continue }
        $rtl = $rt.ToLowerInvariant()
        # lines put right and broken, words only [case aside]: the fixes against the Windows OCR read, the AI
        # against the fixes
        $rawOk = ((Get-CompareText ([string]$r.Raw)).ToLowerInvariant() -ceq $rtl)
        $fixOk = ((Get-CompareText ([string]$r.Fixed)).ToLowerInvariant() -ceq $rtl)
        if (-not $rawOk -and $fixOk) { $rFix++ }
        if ($rawOk -and -not $fixOk) {
            $rBroke++
            foreach ($sp in ([string]$r.Steps -split ' \| ')) { $nm = ($sp -split ':')[0].Trim(); if ($nm -ne '') { $brokeBy[$nm] = 1 + [int]$brokeBy[$nm] } }
        }
        $cols = @(, @('F', 'Fixed'))
        if ($useAi) {
            $aiOk = ((Get-CompareText ([string]$r.Ai)).ToLowerInvariant() -ceq $rtl)
            if (-not $fixOk -and $aiOk) { $aFix++ }
            if ($fixOk -and -not $aiOk) { $aBroke++ }
            $cols += , @('A', 'Ai')
        }
        $ctx = ([regex]::Replace($rt, '\s+', ' ')).Trim()
        foreach ($c in $cols) {
            $ops = @([OcrCompare]::Align((Get-CompareText ([string]$r.($c[1]))), $rt))
            $bad = 0; $refN = 0
            foreach ($op in $ops) {
                $f = $op.Split("`t")
                if ($f[0] -ne 'M' -and $f[0] -ne 'C') { $bad++ }
                if ($f[0] -ne 'D') { $refN++ }
                if ($c[0] -eq 'F' -and ($f[0] -eq 'M' -or $f[0] -eq 'C')) { [void]$ok.Add($f[1].ToLowerInvariant()) }
            }
            # a line worded another way [the reference is another translation] says nothing about misreads
            if ($bad -gt [math]::Max(1, [math]::Floor($refN / 2))) { continue }
            foreach ($op in $ops) {
                $f = $op.Split("`t")
                if ($f[0] -ne 'S' -or $f[1].Length -lt 2) { continue }
                # a misread is a few letters off, not another word
                if ([OcrCompare]::Letters($f[1].ToLowerInvariant(), $f[2].ToLowerInvariant()) -gt [math]::Max(1, [math]::Floor($f[2].Length / 3))) { continue }
                $pairs.Add(('p' + "`t" + $c[0] + "`t" + $f[1] + "`t" + $f[2] + "`t" + $ctx))
            }
        }
    }
    # the words of this track: the read before of the same film and track [and the same kind, test or whole]
    # gives its place
    foreach ($old in @(Get-ChildItem -LiteralPath $tdir -Filter '*.tsv' -ErrorAction SilentlyContinue)) {
        $h = ''
        try { $rd = New-Object System.IO.StreamReader($old.FullName, $OcrDbEnc); try { $h = [string]$rd.ReadLine() } finally { $rd.Close() } } catch { }
        $hf = $h.Split("`t")
        if ($hf.Count -ge 7 -and $hf[1] -eq $film -and $hf[2] -eq $track -and $hf[6] -eq $kind) { Remove-Item -LiteralPath $old.FullName -Force -ErrorAction SilentlyContinue }
    }
    $safe = [regex]::Replace($film, '[^\w\-]+', '_'); if ($safe.Length -gt 40) { $safe = $safe.Substring(0, 40) }
    $name = $now.ToString('yyyyMMdd-HHmmss') + '_' + $safe + '_t' + $track + '.tsv'
    $okList = New-Object System.Collections.Generic.List[string]; foreach ($w in $ok) { $okList.Add($w) }; $okList.Sort([StringComparer]::Ordinal)
    $lines = @(('#film' + "`t" + $film + "`t" + $track + "`t" + (Get-OcrDbLang ([string]$info.Lang)) + "`t" + $AppVersion + "`t" + $now.ToString('yyyy-MM-dd HH:mm') + "`t" + $kind), ('ok' + "`t" + ($okList.ToArray() -join ' '))) + $pairs.ToArray()
    [System.IO.File]::WriteAllLines((Join-Path $tdir $name), [string[]]$lines, $OcrDbEnc)
    $all = @(Get-ChildItem -LiteralPath $tdir -Filter '*.tsv' | Sort-Object Name)
    for ($i = 0; $i -lt $all.Count - $OcrDbTracks; $i++) { Remove-Item -LiteralPath $all[$i].FullName -Force -ErrorAction SilentlyContinue }
    $learn = Update-OcrLearned $dir
    # the run, kept for good
    $hist = Join-Path $dir 'history.tsv'
    if (-not (Test-Path -LiteralPath $hist)) {
        [System.IO.File]::WriteAllText($hist, ((@('#date', 'version', 'film', 'track', 'kind', 'lines', 'matched', 'missed', 'ai', 'raw_lines', 'raw_wer', 'fixed_lines', 'fixed_wer', 'fixed_wer_nocase', 'fixed_case_only', 'ai_lines', 'ai_wer', 'ai_wer_nocase', 'ai_case_only', 'rules_fixed', 'rules_broke', 'ai_fixed', 'ai_broke', 'broke_by', 'learned_on', 'learned_fixes') -join "`t") + "`r`n"), $OcrDbEnc)
    }
    $inv0 = [System.Globalization.CultureInfo]::InvariantCulture
    $pct = { param($a, $b) if ([double]$b -le 0) { return '0.00' }; return (100.0 * [double]$a / [double]$b).ToString('0.00', $inv0) }
    $st = $lc.Stat
    $v = @($now.ToString('yyyy-MM-dd HH:mm'), $AppVersion, $film, $track, $kind, [string]$lc.Total, [string]$lc.Matched, [string]$lc.Missed, $(if ($useAi) { '1' } else { '0' }),
        [string]$st['Raw'].Lines, (& $pct $st['Raw'].WordErr $lc.RefWords),
        [string]$st['Fixed'].Lines, (& $pct $st['Fixed'].WordErr $lc.RefWords), (& $pct $st['Fixed'].WordErrNc $lc.RefWords), [string]$st['Fixed'].CaseOnly)
    if ($useAi) { $v += @([string]$st['Ai'].Lines, (& $pct $st['Ai'].WordErr $lc.RefWords), (& $pct $st['Ai'].WordErrNc $lc.RefWords), [string]$st['Ai'].CaseOnly) } else { $v += @('', '', '', '') }
    $bb = (@($brokeBy.Keys | Sort-Object { [int]$brokeBy[$_] } -Descending | ForEach-Object { $_ + ' ' + $brokeBy[$_] }) -join ', ')
    $v += @([string]$rFix, [string]$rBroke, [string]$aFix, [string]$aBroke, $bb, [string]$info.FixesOn, [string]$learn.Count)
    [System.IO.File]::AppendAllText($hist, ((@($v | ForEach-Object { ([string]$_).Replace("`t", ' ') }) -join "`t") + "`r`n"), $OcrDbEnc)
    $runs = @([System.IO.File]::ReadAllLines($hist, $OcrDbEnc) | Where-Object { $_ -ne '' -and -not $_.StartsWith('#') }).Count
    $kept = @(Get-ChildItem -LiteralPath $tdir -Filter '*.tsv').Count
    return ((T 'Kept in the OCR history [{0}]: {1} runs, the mistakes of the last {2} tracks, {3} learned fixes [{4} new].') -f (Get-OcrDbLang ([string]$info.Lang)), $runs, $kept, $learn.Count, $learn.New)
}

# The learned fixes of one language, from its kept tracks [see above]. Returns @{ Count; New }.
function Update-OcrLearned([string]$dir) {
    $tdir = Join-Path $dir 'tracks'
    $ok = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $pf = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)
    $wn = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)
    foreach ($f in @(Get-ChildItem -LiteralPath $tdir -Filter '*.tsv' -ErrorAction SilentlyContinue)) {
        $ls = [System.IO.File]::ReadAllLines($f.FullName, $OcrDbEnc)
        if ($ls.Count -eq 0) { continue }
        $hf = $ls[0].Split("`t"); if ($hf.Count -lt 2) { continue }
        $film = $hf[1]
        foreach ($ln in $ls) {
            if ($ln.StartsWith("ok`t")) { foreach ($w in $ln.Substring(3).Split(' ')) { if ($w -ne '') { [void]$ok.Add($w) } }; continue }
            if (-not $ln.StartsWith("p`tF`t")) { continue }
            $c = $ln.Split("`t"); if ($c.Count -lt 4) { continue }
            $key = $c[2] + "`t" + $c[3]
            if (-not $pf.ContainsKey($key)) { $pf[$key] = @{ W = $c[2]; R = $c[3]; Films = (New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)); N = 0 } }
            [void]$pf[$key].Films.Add($film); $pf[$key].N = [int]$pf[$key].N + 1
            $wn[$c[2]] = 1 + [int]$wn[$c[2]]
        }
    }
    # rc10: a word written so in real text [the word base, 3 times or more] is a real word, never fixed; a right
    # form written in real text counts as read right
    $wb = $false
    if (Test-Path -LiteralPath (Join-Path $dir 'words.tsv')) {
        try { Add-CachedType 'RazWordBase' $WordBaseSource; $wb = ([RazWordBase]::Load($dir) -gt 0) } catch { $wb = $false }
    }
    $fixFile = Join-Path $dir 'fixes.tsv'
    $keep = New-Object System.Collections.Specialized.OrderedDictionary ([StringComparer]::Ordinal)
    if (Test-Path -LiteralPath $fixFile) {
        foreach ($ln in [System.IO.File]::ReadAllLines($fixFile, $OcrDbEnc)) {
            if ($ln.StartsWith('#')) { continue }
            $c = $ln.Split("`t"); if ($c.Count -lt 2 -or $c[0] -eq '') { continue }
            # read right since, or the fix made a right word wrong: dropped; rc7: and its right form must be one
            # our reads got right somewhere
            $rightOk = ($ok.Contains($c[1].ToLowerInvariant()) -or ($wb -and [RazWordBase]::Uni($c[1]) -ge 3))
            if ($ok.Contains($c[0].ToLowerInvariant()) -or $pf.ContainsKey($c[1] + "`t" + $c[0]) -or -not $rightOk -or ($wb -and [RazWordBase]::Uni($c[0]) -ge 3)) { continue }
            if ($keep.Contains($c[0])) { continue }
            # the films and times seen, brought up to date [a fix of a real word needs three films, see the OCR]
            $pk = $c[0] + "`t" + $c[1]
            if ($pf.ContainsKey($pk) -and $c.Count -ge 5) {
                $fo = 0; if ($c[2] -match '^\d+$') { $fo = [int]$c[2] }
                $so = 0; if ($c[3] -match '^\d+$') { $so = [int]$c[3] }
                $ln = ($c[0] + "`t" + $c[1] + "`t" + [math]::Max($fo, $pf[$pk].Films.Count) + "`t" + [math]::Max($so, [int]$pf[$pk].N) + "`t" + $c[4])
            }
            $keep[$c[0]] = $ln
        }
    }
    $new = 0
    foreach ($e in @($pf.Values)) {
        if ($e.Films.Count -lt 2 -or $e.W.Length -lt 2 -or $keep.Contains($e.W)) { continue }
        if ($e.W.ToLowerInvariant() -ceq $e.R.ToLowerInvariant() -or $ok.Contains($e.W.ToLowerInvariant())) { continue }
        # rc7: the right form must be a word our reads got right somewhere: a reference SRT that is itself an OCR
        # rip ["lntr\u0103", "lart\u0103-m\u0103", "SlM"] does not teach its own misreads
        if (-not ($ok.Contains($e.R.ToLowerInvariant()) -or ($wb -and [RazWordBase]::Uni($e.R) -ge 3))) { continue }
        if ($wb -and [RazWordBase]::Uni($e.W) -ge 3) { continue }
        if ([double]$e.N -lt 0.8 * [double]$wn[$e.W]) { continue }
        $keep[$e.W] = ($e.W + "`t" + $e.R + "`t" + $e.Films.Count + "`t" + $e.N + "`t" + (Get-Date -Format 'yyyy-MM-dd'))
        $new++
    }
    $out = @("#wrong`tright`tfilms`tseen`tadded")
    foreach ($k in $keep.Keys) { $out += [string]$keep[$k] }
    [System.IO.File]::WriteAllLines($fixFile, [string[]]$out, $OcrDbEnc)
    return @{ Count = $keep.Count; New = $new }
}

# The OCR history of every language, as text: the runs, the most common mistakes, the learned fixes
function Show-OcrHistory {
    $root = Join-Path $AppRoot 'ocr_learn'
    $sb = New-Object System.Text.StringBuilder
    $langs = @()
    if (Test-Path -LiteralPath $root) { $langs = @(Get-ChildItem -LiteralPath $root -Directory | Sort-Object Name) }
    if ($langs.Count -eq 0) { [void]$sb.AppendLine((T 'No OCR history yet. Switch on "Keep OCR results compared with a reference" for the film, then compare a read with a reference SRT in the OCR window.')) }
    $cut = { param($x, [int]$n) $x = [string]$x; if ($x.Length -gt $n) { return $x.Substring(0, $n - 1) + '~' }; return $x.PadRight($n) }
    foreach ($ld in $langs) {
        [void]$sb.AppendLine(('==== ' + $ld.Name + ' ').PadRight(118, '='))
        [void]$sb.AppendLine('')
        # rc10: the word base
        $wsrc = Join-Path $ld.FullName 'sources.tsv'; $wwords = Join-Path $ld.FullName 'words.tsv'
        if (Test-Path -LiteralPath $wwords) {
            $nsrc = 0; if (Test-Path -LiteralPath $wsrc) { $nsrc = @([System.IO.File]::ReadLines($wsrc, $OcrDbEnc) | Where-Object { $_ -ne '' -and -not $_.StartsWith('#') }).Count }
            $nw = 0; foreach ($x in [System.IO.File]::ReadLines($wwords, $OcrDbEnc)) { $nw++ }
            [void]$sb.AppendLine(((T 'Word base: {0} files, {1} different words') -f $nsrc, $nw))
            [void]$sb.AppendLine('')
        }
        # the runs
        $hist = Join-Path $ld.FullName 'history.tsv'
        [void]$sb.AppendLine((T 'Runs [kept for good]'))
        [void]$sb.AppendLine(('{0} {1} {2} {3,6}  {4,-22} {5,-22} {6,-9} {7}' -f (& $cut 'date' 16), (& $cut 'version' 13), (& $cut 'film' 30), 'lines', 'fixed: wrong/wer/wer*', 'with AI: wrong/wer/wer*', 'rules +/-', 'AI +/-'))
        if (Test-Path -LiteralPath $hist) {
            foreach ($ln in [System.IO.File]::ReadAllLines($hist, $OcrDbEnc)) {
                if ($ln -eq '' -or $ln.StartsWith('#')) { continue }
                $c = $ln.Split("`t"); if ($c.Count -lt 24) { continue }
                $tot = [math]::Max(1, [int]$c[5])
                $inv1 = [System.Globalization.CultureInfo]::InvariantCulture
                $fl = [string]::Format($inv1, '{0:0.0}%/{1}%/{2}%', (100.0 * [int]$c[11] / $tot), $c[12], $c[13])
                $al = ''; if ($c[8] -eq '1') { $al = [string]::Format($inv1, '{0:0.0}%/{1}%/{2}%', (100.0 * [int]$c[15] / $tot), $c[16], $c[17]) }
                $nm = $c[2]; if ($c[4] -eq 'test') { $nm = $nm + ' [test]' }
                $ai2 = ''; if ($c[8] -eq '1') { $ai2 = '+' + $c[21] + '/-' + $c[22] }
                [void]$sb.AppendLine(('{0} {1} {2} {3,6}  {4,-22} {5,-22} {6,-9} {7}' -f (& $cut $c[0] 16), (& $cut $c[1] 13), (& $cut $nm 30), $c[5], $fl, $al, ('+' + $c[19] + '/-' + $c[20]), $ai2))
            }
        }
        [void]$sb.AppendLine((T 'wrong = lines not exactly like the reference, wer = word error rate, wer* = the same without case, rules and AI = lines they put right [+] and broke [-], case aside.'))
        [void]$sb.AppendLine('')
        # the learned fixes and the mistakes of the kept tracks
        $fixes = New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)
        $ff = Join-Path $ld.FullName 'fixes.tsv'
        if (Test-Path -LiteralPath $ff) { foreach ($ln in [System.IO.File]::ReadAllLines($ff, $OcrDbEnc)) { if ($ln.StartsWith('#')) { continue }; $c = $ln.Split("`t"); if ($c.Count -ge 2) { $fixes[$c[0]] = $c[1] } } }
        $agg = @{ F = (New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)); A = (New-Object System.Collections.Hashtable ([StringComparer]::Ordinal)) }
        $nt = 0
        $okAll = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $ld.FullName 'tracks') -Filter '*.tsv' -ErrorAction SilentlyContinue)) {
            $nt++
            $ls = [System.IO.File]::ReadAllLines($f.FullName, $OcrDbEnc)
            if ($ls.Count -eq 0) { continue }
            $film = ($ls[0].Split("`t"))[1]
            foreach ($ln in $ls) {
                if ($ln.StartsWith("ok`t")) { foreach ($w in $ln.Substring(3).Split(' ')) { if ($w -ne '') { [void]$okAll.Add($w) } }; continue }
                if (-not $ln.StartsWith("p`t")) { continue }
                $c = $ln.Split("`t"); if ($c.Count -lt 4 -or -not $agg.ContainsKey($c[1])) { continue }
                $key = $c[2] + ' -> ' + $c[3]
                $h = $agg[$c[1]]
                if (-not $h.ContainsKey($key)) { $h[$key] = @{ W = $c[2]; R = $c[3]; Films = (New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)); N = 0 } }
                [void]$h[$key].Films.Add($film); $h[$key].N = [int]$h[$key].N + 1
            }
        }
        foreach ($part in @(@('F', (T 'Most common mistakes of our read [without AI], last {0} tracks'), 30), @('A', (T 'Most common mistakes with AI [what went in the SRT], last {0} tracks'), 15))) {
            $h = $agg[$part[0]]
            if ($h.Count -eq 0) { continue }
            [void]$sb.AppendLine(([string]$part[1] -f $nt))
            $top = @($h.Keys | Sort-Object @{ Expression = { $h[$_].Films.Count }; Descending = $true }, @{ Expression = { $h[$_].N }; Descending = $true } | Select-Object -First ([int]$part[2]))
            foreach ($k in $top) {
                $mk = ''; if ($fixes.ContainsKey([string]$h[$k].W)) { $mk = '  *' }
                # rc9: the reference's word never read right by us: most likely the reference's own misread
                # [an SRT that is itself an OCR rip: "lart\u0103", "SlM"]; never learned
                elseif (-not $okAll.Contains(([string]$h[$k].R).ToLowerInvariant())) { $mk = '  ' + (T '[the reference?]') }
                [void]$sb.AppendLine(('  {0}  {1}{2}' -f (& $cut $k 40), ((T '{0} films, {1} times') -f $h[$k].Films.Count, $h[$k].N), $mk))
            }
            [void]$sb.AppendLine('')
        }
        [void]$sb.AppendLine((T '[the reference?] = we never read the right word anywhere: most likely a misread in the reference itself. Never learned.'))
        [void]$sb.AppendLine(((T 'Learned fixes: {0}  [a word read wrong in 2 films or more and never right as read; * in the lists above]') -f $fixes.Count))
        $fl2 = @($fixes.Keys | Sort-Object | ForEach-Object { $_ + ' -> ' + $fixes[$_] })
        for ($i = 0; $i -lt $fl2.Count; $i += 4) { [void]$sb.AppendLine(('  ' + (@($fl2[$i..([math]::Min($fl2.Count, $i + 4) - 1)] | ForEach-Object { (& $cut $_ 28) }) -join ' '))) }
        [void]$sb.AppendLine('')
    }
    Show-OcrTable ($sb.ToString()) (T 'OCR history')
}

# ---- 1.2.1-rc10: the word base from ordinary SRT files [see core.ps1] ----
function Add-WordBase {
    $a = Show-Ask 'Word base' 'Builds the word base from ordinary SRT files of any films, with proper accents [they do not need to match anything you read]. Pick SRT files, or a folder: every SRT in it and in the folders below. The language comes from the file name [Film.rum.srt] or from the text.' @('SRT files...', 'A folder...', 'Cancel')
    $files = @()
    if ($a -eq 'SRT files...') {
        $d = New-Object Microsoft.Win32.OpenFileDialog
        $d.Title = (T 'SRT files for the word base')
        $d.Filter = (T 'Subtitle files') + ' (*.srt)|*.srt'
        $d.Multiselect = $true
        if (-not $d.ShowDialog()) { return }
        $files = @($d.FileNames)
    }
    elseif ($a -eq 'A folder...') {
        Add-Type -AssemblyName System.Windows.Forms
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = (T 'SRT files for the word base')
        if ($d.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $files = @(Get-ChildItem -LiteralPath $d.SelectedPath -Filter '*.srt' -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    else { return }
    if ($files.Count -eq 0) { Gui-Msg (T 'Nothing was added.'); return }
    Add-CachedType 'RazWordBase' $WordBaseSource
    $byLang = @{}
    $skip = New-Object System.Collections.Generic.List[string]
    $warn = New-Object System.Collections.Generic.List[string]
    $i = 0
    foreach ($f in $files) {
        $i++; if ($i % 5 -eq 0) { Wait-Ui 1 }
        $g = Get-SubFileGuess $f
        $lang = Get-OcrDbLang ([string]$g.Lang)
        if ($lang -eq 'und') { $skip.Add(([System.IO.Path]::GetFileName($f) + ': ' + (T 'the language is not known [put it in the name: Film.rum.srt]'))); continue }
        if (-not $byLang.ContainsKey($lang)) { $byLang[$lang] = New-Object System.Collections.Generic.List[string] }
        $byLang[$lang].Add($f)
    }
    $sb = New-Object System.Text.StringBuilder
    $sha = [System.Security.Cryptography.SHA1]::Create()
    foreach ($lang in @($byLang.Keys | Sort-Object)) {
        $dir = Get-OcrDbDir $lang
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        [void][RazWordBase]::Load($dir)
        $srcFile = Join-Path $dir 'sources.tsv'
        $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        if (Test-Path -LiteralPath $srcFile) { foreach ($ln in [System.IO.File]::ReadAllLines($srcFile, $OcrDbEnc)) { $c = $ln.Split("`t"); if ($c[0] -ne '' -and -not $c[0].StartsWith('#')) { [void]$seen.Add($c[0]) } } }
        else { [System.IO.File]::WriteAllText($srcFile, "#sha1`tfile`tadded`twords`taccents`r`n", $OcrDbEnc) }
        $acc = ''
        if ($lang -eq 'rum') { $acc = [regex]::Unescape('\u0103\u00E2\u00EE\u0219\u021B\u0102\u00C2\u00CE\u0218\u021A') }
        $added = 0; $wordsAdded = [long]0
        foreach ($f in $byLang[$lang]) {
            Wait-Ui 1
            $nm = [System.IO.Path]::GetFileName($f)
            $txt = ''
            try { $txt = [string](Get-SubTextFix $f $lang).Text } catch { }
            if ($txt -eq '') { $skip.Add(($nm + ': ' + (T 'could not be read'))); continue }
            $h = [System.BitConverter]::ToString($sha.ComputeHash($OcrDbEnc.GetBytes(([regex]::Replace($txt, '\s+', ' ')).Trim()))).Replace('-', '')
            if ($seen.Contains($h)) { $skip.Add(($nm + ': ' + (T 'already in the word base'))); continue }
            $ms = [RazWordBase]::Measure($txt, $acc)
            if ($ms[0] -lt 300) { $skip.Add(($nm + ': ' + (T 'too few words'))); continue }
            $pct = 0; if ($ms[0] -gt 0) { $pct = [math]::Round(100.0 * $ms[1] / $ms[0]) }
            # many Romanian SRTs online have no accents, or only a few: they would teach the plain forms
            if ($lang -eq 'rum' -and $ms[1] -lt 0.08 * $ms[0]) { $skip.Add(($nm + ': ' + ((T 'too few accents [{0}% of the words; real Romanian text has about 20%]') -f $pct))); continue }
            if ($ms[2] -gt [math]::Max(5, 0.002 * $ms[0])) { $warn.Add(($nm + ': ' + ((T 'looks like an OCR rip [{0} misread-looking words]; added') -f $ms[2]))) }
            $wordsAdded += [RazWordBase]::AddText($txt)
            $added++
            [void]$seen.Add($h)
            [System.IO.File]::AppendAllText($srcFile, ($h + "`t" + $nm.Replace("`t", ' ') + "`t" + (Get-Date -Format 'yyyy-MM-dd HH:mm') + "`t" + $ms[0] + "`t" + $pct + "`r`n"), $OcrDbEnc)
        }
        if ($added -gt 0) { [RazWordBase]::Save() }
        [void]$sb.AppendLine(((T 'Word base [{0}]: {1} files added, {2} words; now {3} files, {4} different words, {5} word pairs.') -f $lang, $added, $wordsAdded, $seen.Count, [RazWordBase]::Words, [RazWordBase]::Pairs))
    }
    if ($byLang.Count -eq 0) { [void]$sb.AppendLine((T 'Nothing was added.')) }
    if ($warn.Count -gt 0) { [void]$sb.AppendLine(''); foreach ($x in $warn) { [void]$sb.AppendLine(('  ' + $x)) } }
    if ($skip.Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine((T 'Left out:'))
        foreach ($x in $skip) { [void]$sb.AppendLine(('  ' + $x)) }
    }
    Show-OcrTable ($sb.ToString()) (T 'Word base')
}

# rc11: AI OCR is used when it is downloaded, unless Setup turned it off
function Get-OcrAiFlag {
    $c = Get-Config $G.Here
    if ([string]$c['OCR_AI'] -eq 'off') { return '0' }
    if (Test-AiOcrReady) { return '1' }
    return '0'
}

# rc15: which readers the OCR uses, for the line under the OCR switches [Setup and updates turns them on and off]
function Get-OcrReadersText {
    $c = Get-Config $G.Here
    $on = @((T 'Windows OCR')); $off = @(); $none = @()
    $hp = Get-AiHeavyPaths
    $hvName = 'Qwen3-VL'; if ($hp.Name -ne '') { $hvName = $hp.Name }
    foreach ($r in @(@('OCR_AI', (Test-AiOcrReady), (T 'AI OCR [GLM-OCR]')), @('OCR_TESS', (Test-TessReady), (T 'Tesseract')), @('OCR_HEAVY', (Test-AiHeavyReady), ((T 'heavier AI [{0}]') -f $hvName)))) {
        if (-not [bool]$r[1]) { $none += [string]$r[2] }
        elseif ([string]$c[[string]$r[0]] -eq 'off') { $off += [string]$r[2] }
        else { $on += [string]$r[2] }
    }
    $s = (T 'Readers: {0}.') -f ($on -join ', ')
    if ($off.Count -gt 0) { $s += ' ' + ((T 'Turned off: {0}.') -f ($off -join ', ')) }
    if ($none.Count -gt 0) { $s += ' ' + ((T 'Not downloaded: {0}.') -f ($none -join ', ')) }
    return $s
}

# rc15: the OCR run's steps [the helper writes stage.txt in its folder] in the log under the OCR buttons
function Update-OcrLog([string]$dir) {
    try {
        $f = Join-Path $dir 'stage.txt'
        if (-not (Test-Path -LiteralPath $f)) { return }
        $txt = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8).TrimEnd()
        if ($txt -ne '' -and $txt -cne [string]$G.tbSubOcrLog.Text) { $G.tbSubOcrLog.Text = $txt; $G.tbSubOcrLog.ScrollToEnd() }
    }
    catch { }
}

function Start-OcrLog([string]$what) {
    $G.tbSubOcrLog.Text = $what
    $G.tbSubOcrLog.ClearValue([System.Windows.Controls.Control]::ForegroundProperty)
}

# rc13: Tesseract and the heavier AI, the same way [used when downloaded, unless turned off]
function Get-OcrTessFlag {
    $c = Get-Config $G.Here
    if ([string]$c['OCR_TESS'] -eq 'off') { return '0' }
    if (Test-TessReady) { return '1' }
    return '0'
}

function Get-OcrHeavyFlag {
    $c = Get-Config $G.Here
    if ([string]$c['OCR_HEAVY'] -eq 'off') { return '0' }
    if (Test-AiHeavyReady) { return '1' }
    return '0'
}

# The selected picture track of the one selected film, or a message
function Get-SelectedPgs {
    $sel = @($G.lvQueue.SelectedItems)
    if ($sel.Count -ne 1) { return $null }
    $it = $sel[0]
    if ($G.lbSubs.SelectedIndex -lt 0) { Gui-Msg 'Select a subtitle track in the list first.'; return $null }
    $k = [int]$G.SubRows[$G.lbSubs.SelectedIndex]
    $t = $null
    foreach ($x in $it.SubTracks) { if ([int]$x.Index -eq $k) { $t = $x } }
    if ($null -eq $t) { return $null }
    if ([bool]$t.Ext -or [string]$t.Display -notmatch 'hdmv_pgs_subtitle') { Gui-Msg 'This track is already text, or not a Blu-ray picture subtitle [PGS], so there is nothing to read.'; return $null }
    return @($it, $t)
}

# rc11: the whole picture track read to an SRT next to the film, before the encode. Pressing the button
# again while it reads stops it.
function Save-SubSrt {
    if ($null -ne $G.SrtProc) {
        try { if (-not $G.SrtProc.HasExited) { & taskkill.exe /T /F /PID $G.SrtProc.Id 2>&1 | Out-Null } } catch { }
        $G.SrtStop = $true
        return
    }
    $pick = Get-SelectedPgs
    if ($null -eq $pick) { return }
    $it = $pick[0]; $t = $pick[1]
    $k = [int]$t.Index
    # rc13: Film.eng.ai.srt when the AI reads it too, Film.eng.ocr.srt without [the name follows what really ran]
    $aiFlag = Get-OcrAiFlag
    $how = 'ocr'; if ($aiFlag -eq '1') { $how = 'ai' }
    $dest = Get-SideSubPath ([string]$it.Path) ([string]$t.Lang) ([bool]$t.Sdh) ([bool]$t.Forced) $how
    if (Test-Path -LiteralPath $dest) {
        $a = Show-Ask 'Read to SRT now' ((T 'This file is already there:') + "`r`n" + [System.IO.Path]::GetFileName($dest) + "`r`n`r`n" + (T 'Read the track again and replace it?')) @('Replace', 'Cancel')
        if ($a -ne 'Replace') { return }
    }
    $dir = Join-Path $env:TEMP ('razav1_srt_' + $PID + '_' + $k)
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $psExe = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    $psi.Arguments = (@('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $AppRoot 'av1_helper.ps1'), '-Mode', 'ocr', '-Source', [string]$it.Path, '-OcrTracks', ([string]$k + ':' + [string]$t.Lang), '-OcrDir', $dir, '-OcrAi', $aiFlag, '-OcrFixes', (Get-Choice 'ocr_fixes' ([string]$it.OcrFixes)), '-OcrWords', (Get-Choice 'ocr_words' ([string]$it.OcrWords)), '-OcrInk', (Get-Choice 'ocr_ink' ([string]$it.OcrInk)), '-OcrTess', (Get-OcrTessFlag), '-OcrHeavy', (Get-OcrHeavyFlag)) | ForEach-Object { Quote-Arg $_ }) -join ' '
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardOutput = $true
    $old = $G.btnSubOcrNow.Content
    $G.btnSubOcrTest.IsEnabled = $false
    $G.SrtStop = $false
    $msg = ''
    $review = ''
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
        $G.SrtProc = $p
        $errTask = $p.StandardError.ReadToEndAsync()
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $pf = Join-Path $dir ('prog_' + $k + '.txt')
        $G.btnSubOcrNow.Content = (T 'Starting... [press to stop]')
        Start-OcrLog (T 'Starting...')
        while (-not $p.HasExited) {
            Wait-Ui 150
            Update-OcrLog $dir
            try {
                if (Test-Path -LiteralPath $pf) {
                    $pr = ([System.IO.File]::ReadAllText($pf)).Trim().Split('|')
                    if ($pr.Count -ge 2) { $G.btnSubOcrNow.Content = ((T 'Reading {0} of {1}... [press to stop]') -f $pr[0], $pr[1]) }
                }
            }
            catch { }
        }
        Update-OcrLog $dir
        $sf = Join-Path $dir ('sub_' + $k + '.txt')
        $srt = Join-Path $dir ('sub_' + $k + '.srt')
        if ($G.SrtStop) { $msg = (T 'Stopped. Nothing was saved.') }
        elseif ((Test-Path -LiteralPath $sf) -and (Test-Path -LiteralPath $srt)) {
            $rf = ([System.IO.File]::ReadAllText($sf)).Trim().Split('|')
            $aiRan = ($rf.Count -ge 7 -and [string]$rf[6] -ne '')
            $saveOk = $true
            if ($rf[0] -eq 'OK' -and [int]$rf[1] -gt 0 -and $how -eq 'ai' -and -not $aiRan) {
                # the AI did not start [see the note in the lines]: the file is named for what read it
                $dest = Get-SideSubPath ([string]$it.Path) ([string]$t.Lang) ([bool]$t.Sdh) ([bool]$t.Forced) 'ocr'
                if (Test-Path -LiteralPath $dest) {
                    $a2 = Show-Ask 'Read to SRT now' ((T 'The AI OCR did not run, so this was read without it. This file is already there:') + "`r`n" + [System.IO.Path]::GetFileName($dest) + "`r`n`r`n" + (T 'Read the track again and replace it?')) @('Replace', 'Cancel')
                    if ($a2 -ne 'Replace') { $saveOk = $false; $msg = (T 'Nothing was saved.') }
                }
            }
            if ($saveOk -and $rf[0] -eq 'OK' -and [int]$rf[1] -gt 0) {
                Copy-Item -LiteralPath $srt -Destination $dest -Force
                $msg = ((T 'Saved {0}: {1} subtitles, {2} marked unsure.') -f [System.IO.Path]::GetFileName($dest), $rf[1], $rf[3])
                if ($aiRan) { $msg += ' ' + (T '[read with AI OCR]') } else { $msg += ' ' + (T '[read without AI]') }
                $tfile = Join-Path $dir ('test_' + $k + '.txt')
                if (Test-Path -LiteralPath $tfile) { $review = [System.IO.File]::ReadAllText($tfile) }
                if ($rf.Count -ge 7 -and $rf[6] -ne '') { $msg += ' ' + ((T 'AI OCR: its read used for {0}, not used for {1}.') -f $rf[6].Split('/')[0], $rf[6].Split('/')[1]) }
                Add-SideSubToItem $it $t $dest
            }
            elseif (-not $saveOk) { }
            elseif ($rf[0] -eq 'OK') { $msg = (T 'No text was read from this track. Nothing was saved.') }
            else { $msg = (T 'The track could not be read:') + ' ' + ($rf[1..($rf.Count - 1)] -join '|') }
        }
        else {
            $e = ''
            try { $e = [string]$errTask.Result } catch { }
            $msg = (T 'Reading the track did not work.') + ' ' + $e
        }
    }
    catch { $msg = (T 'Reading the track did not work.') + ' ' + $_.Exception.Message }
    finally {
        $G.SrtProc = $null
        $G.btnSubOcrNow.Content = $old
        $G.btnSubOcrTest.IsEnabled = $true
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($review -ne '') {
        if ((Show-Ask 'Read to SRT now' $msg @('Show the lines', 'OK')) -eq 'Show the lines') { Show-OcrTable $review (T 'Read to SRT now: every line, as read and as fixed') (Get-OcrInfo $it $t 'full') }
    }
    else { Gui-Msg $msg }
}

# rc11: a new file next to the film joins the list: in the place of its picture track [Image subtitles on
# text only; the picture track is dropped and the default moves with it] or just before it
function Add-SideSubToItem($it, $t, [string]$dest) {
    $it.SubTracks = Get-SubTracks ([string]$it.Path)
    $side = $null
    foreach ($x in $it.SubTracks) { if ([bool]$x.Ext -and [string]$x.File -eq $dest) { $side = $x } }
    if ($null -eq $side) { return }
    $list = New-Object System.Collections.ArrayList
    foreach ($q in @($it.SubKeep)) { [void]$list.Add([int]$q) }
    $si = [int]$side.Index; $pk = [int]$t.Index
    if ($list.Contains($si)) { $list.Remove($si) }
    # rc13: the other read of the same track [.ocr or .ai] that is kept gives its place to the new one
    $sib = $null
    foreach ($x in $it.SubTracks) {
        if ([bool]$x.Ext -and [string]$x.File -ne $dest -and [string]$x.Ocr -ne '' -and [string]$x.Lang -eq [string]$side.Lang -and [bool]$x.Sdh -eq [bool]$side.Sdh -and [bool]$x.Forced -eq [bool]$side.Forced -and $list.Contains([int]$x.Index)) { $sib = $x }
    }
    $pos = $list.IndexOf($pk)
    if ($null -ne $sib) {
        $sp = $list.IndexOf([int]$sib.Index)
        $list[$sp] = $si
        if ([int]$it.SubDefault -eq [int]$sib.Index) { $it.SubDefault = $si }
    }
    elseif ($pos -lt 0) { [void]$list.Add($si) }
    elseif ([string]$it.SubOcr -eq 'replace') {
        $list[$pos] = $si
        if ([int]$it.SubDefault -eq $pk) { $it.SubDefault = $si }
    }
    else { $list.Insert($pos, $si) }
    $it.SubKeep = @($list.ToArray() | ForEach-Object { [int]$_ })
    $G.Loading = $true
    try { Fill-Subs $it $si } finally { $G.Loading = $false }
    Update-TabMarks $it
    try { Save-Queue } catch { }
}

# 1.2.0: the languages the Add file... dialog offers [one code each, the ones files usually carry first]
$AddSubLangs = @('eng', 'rum', 'fre', 'ger', 'spa', 'ita', 'por', 'dut', 'pol', 'hun', 'cze', 'slo', 'hrv', 'srp', 'slv', 'bul', 'rus', 'ukr', 'gre', 'tur', 'swe', 'dan', 'nor', 'fin', 'est', 'lav', 'lit', 'ice', 'cat', 'baq', 'glg', 'heb', 'ara', 'per', 'hin', 'tha', 'vie', 'ind', 'may', 'jpn', 'chi', 'kor')

# 1.2.0: a subtitle file's language, SDH and forced from its name and its text. The name counts first [a
# language code or name, "sdh"/"cc"/"hi", "forced"]; then the text: Romanian letters and words, the most
# common words of a few languages, and many [sounds] for SDH. Returns @{ Lang; Sdh; Forced; From }.
function Get-SubFileGuess([string]$path) {
    $res = @{ Lang = 'und'; Sdh = $false; Forced = $false; From = '' }
    $nm = [System.IO.Path]::GetFileNameWithoutExtension($path).ToLowerInvariant()
    $names = @{ english = 'eng'; romanian = 'rum'; romana = 'rum'; french = 'fre'; francais = 'fre'; german = 'ger'; deutsch = 'ger'; spanish = 'spa'; espanol = 'spa'; italian = 'ita'; italiano = 'ita'; portuguese = 'por'; dutch = 'dut'; polish = 'pol'; hungarian = 'hun'; magyar = 'hun'; russian = 'rus'; greek = 'gre'; turkish = 'tur' }
    foreach ($part in [regex]::Split($nm, '[\.\s_\-\[\]\(\)]+')) {
        if ($part -eq '') { continue }
        if ($part -eq 'forced') { $res.Forced = $true }
        elseif (@('sdh', 'cc', 'hi', 'hoh') -contains $part) { $res.Sdh = $true }
        elseif ($names.ContainsKey($part)) { $res.Lang = $names[$part]; $res.From = 'name' }
        elseif ($part.Length -eq 3 -and $LangNames.ContainsKey($part) -and @('und', 'may', 'per', 'ice', 'cat', 'est', 'tha', 'ind') -notcontains $part) { $res.Lang = $part; $res.From = 'name' }
        elseif ($part.Length -eq 2 -and $Lang2To3.ContainsKey($part) -and @('hi', 'cc') -notcontains $part) { $res.Lang = $Lang2To3[$part]; $res.From = 'name' }
    }
    $txt = ''
    try { $txt = [string](Get-SubTextFix $path $res.Lang).Text } catch { }
    if ($txt -eq '') { return $res }
    $body = ($txt -replace '(?m)^\d+\s*$', '' -replace '(?m)^.*-->.*$', '').ToLowerInvariant()
    if ($res.Lang -eq 'und') {
        $score = @{}
        $words = @{
            eng = @('the', 'you', 'and', 'what', 'this', 'that', 'it''s', 'don''t')
            rum = @('si', 'nu', 'ca', 'sa', 'ce', 'mai', 'este', 'esti', 'pentru', 'asta')
            fre = @('le', 'les', 'est', 'vous', 'pas', 'une', 'c''est', 'je')
            ger = @('ich', 'und', 'nicht', 'das', 'ist', 'sie', 'wir', 'du')
            spa = @('que', 'el', 'los', 'es', 'por', 'una', 'pero', 'como')
            ita = @('che', 'non', 'il', 'per', 'sono', 'una', 'questo', 'cosa')
            por = @('que', 'nao', 'voce', 'uma', 'para', 'com', 'isso', 'esta')
        }
        # the words without their accents ["si" for the Romanian and, "nao" for the Portuguese no]
        $plain = [regex]::Replace($body.Normalize([System.Text.NormalizationForm]::FormD), '\p{Mn}', '')
        $toks = @([regex]::Matches($plain, "[\p{L}']+") | Select-Object -First 4000 | ForEach-Object { $_.Value })
        $cnt = @{}; foreach ($w in $toks) { $cnt[$w] = 1 + [int]$cnt[$w] }
        foreach ($l in $words.Keys) { $n = 0; foreach ($w in $words[$l]) { $n += [int]$cnt[$w] }; $score[$l] = $n }
        # Romanian letters settle it
        $ro = ([regex]::Matches($body, '[\u0103\u0219\u021b\u015f\u0163]')).Count
        if ($ro -ge 10) { $score['rum'] += $ro }
        $best = 'und'; $bv = 0
        foreach ($l in $score.Keys) { if ($score[$l] -gt $bv) { $bv = $score[$l]; $best = $l } }
        if ($bv -ge 15) { $res.Lang = $best; $res.From = 'text' }
    }
    if (-not $res.Sdh) {
        $lines = @($body -split "`n" | Where-Object { $_.Trim() -ne '' })
        $br = @($lines | Where-Object { $_ -match '[\[\(][^\]\)]{2,40}[\]\)]' }).Count
        if ($lines.Count -gt 50 -and $br -gt $lines.Count * 0.05) { $res.Sdh = $true }
    }
    return $res
}

# 1.2.0: the dialog; returns @{ Lang; Sdh; Forced } or $null when cancelled
function Show-AddSubDialog([string]$path, $guess) {
    $owner = Get-TopWindow
    $w = Load-Xaml $AddSubXaml
    try { if ($null -ne $owner -and $owner.IsVisible) { $w.Owner = $owner } else { $w.WindowStartupLocation = 'CenterScreen' } } catch { }
    $w.Title = (T 'Add a subtitle file')
    $w.FindName('txtAddSubFile').Text = $path
    $cb = $w.FindName('cbAddSubLang')
    $codes = @($AddSubLangs) + @('und')
    foreach ($c in $codes) {
        $nmL = [string]$LangNames[$c]; if ($c -eq 'und') { $nmL = (T 'Unknown') }
        [void]$cb.Items.Add($nmL + '  [' + $c + ']')
    }
    $gl = [string]$guess.Lang
    if ($gl -eq 'ron') { $gl = 'rum' }
    $ix = [array]::IndexOf([string[]]$codes, $gl); if ($ix -lt 0) { $ix = $codes.Count - 1 }
    $cb.SelectedIndex = $ix
    $w.FindName('chkAddSubSdh').IsChecked = [bool]$guess.Sdh
    $w.FindName('chkAddSubForced').IsChecked = [bool]$guess.Forced
    $why = (T 'Nothing in the name or the text told the language: pick it.')
    if ($guess.From -eq 'name') { $why = (T 'The language comes from the file name.') }
    elseif ($guess.From -eq 'text') { $why = (T 'The language was guessed from the text.') }
    $w.FindName('txtAddSubGuess').Text = $why
    $G.AddSubResult = $null
    $G.AddSubWin = $w
    $G.AddSubCodes = $codes
    $w.FindName('btnAddSubOk').Add_Click({
            $win = $G.AddSubWin
            $G.AddSubResult = @{ Lang = [string]$G.AddSubCodes[$win.FindName('cbAddSubLang').SelectedIndex]; Sdh = [bool]$win.FindName('chkAddSubSdh').IsChecked; Forced = [bool]$win.FindName('chkAddSubForced').IsChecked }
            $win.Close()
        })
    [void]$w.ShowDialog()
    $G.AddSubWin = $null
    return $G.AddSubResult
}

# 1.2.0: Add file...: subtitle files from anywhere join the selected film. Each is copied next to the film
# under the name RazAV1 reads [Film.rum.srt, .sdh / .forced added; .2, .3 when that name is taken by another
# file] and kept, at the end of the kept tracks.
function Add-SubFiles {
    $sel = @($G.lvQueue.SelectedItems)
    if ($sel.Count -ne 1) { Gui-Msg (T 'Select one film in the queue first.'); return }
    $it = $sel[0]
    $d = New-Object Microsoft.Win32.OpenFileDialog
    $d.Filter = (T 'Subtitle files') + ' (*.srt)|*.srt'
    $d.Multiselect = $true
    try { $d.InitialDirectory = Split-Path -Parent ([string]$it.Path) } catch { }
    if (-not $d.ShowDialog()) { return }
    $added = @()
    foreach ($src in $d.FileNames) {
        $g = Get-SubFileGuess $src
        $r = Show-AddSubDialog $src $g
        if ($null -eq $r) { continue }
        $dest = Get-SideSubPath ([string]$it.Path) $r.Lang $r.Sdh $r.Forced
        if ([string]::Equals([System.IO.Path]::GetFullPath($src), [System.IO.Path]::GetFullPath($dest), [System.StringComparison]::OrdinalIgnoreCase)) {
            # already next to the film under that name
        }
        else {
            $k = 2
            while ((Test-Path -LiteralPath $dest) -and -not ((Get-FileHash -LiteralPath $dest -Algorithm MD5).Hash -eq (Get-FileHash -LiteralPath $src -Algorithm MD5).Hash)) {
                $dest = [System.IO.Path]::ChangeExtension((Get-SideSubPath ([string]$it.Path) $r.Lang $r.Sdh $r.Forced), $null).TrimEnd('.') + '.' + $k + '.srt'
                $k++
            }
            if (-not (Test-Path -LiteralPath $dest)) {
                try { Copy-Item -LiteralPath $src -Destination $dest -ErrorAction Stop }
                catch { Gui-Msg ((T 'Could not copy the file next to the film:') + "`r`n" + $_.Exception.Message); continue }
            }
        }
        [void](Update-SideSubs $it)
        $side = $null
        foreach ($x in @($it.SubTracks)) { if ([bool]$x.Ext -and [string]$x.File -eq $dest) { $side = $x } }
        if ($null -ne $side) {
            $keep = @($it.SubKeep | ForEach-Object { [int]$_ })
            if ($keep -notcontains [int]$side.Index) { $it.SubKeep = @($keep + @([int]$side.Index)) }
            $added += [System.IO.Path]::GetFileName($dest)
        }
    }
    if ($added.Count -eq 0) { return }
    $G.Loading = $true
    try { Fill-Subs $it -1 } finally { $G.Loading = $false }
    Update-TabMarks $it
    try { Save-Queue } catch { }
    Gui-Msg ((T 'Added and kept next to the film:') + "`r`n" + ($added -join "`r`n"))
}

# 1.2.0: Convert to UTF-8...: a UTF-8 copy [with a byte order mark, which TVs and old players need to see
# UTF-8] of a subtitle file in an old encoding, next to the film. A file already next to the film keeps its
# name with .utf8 before .srt [Film.rum.sdh.utf8.srt]; a file from elsewhere gets the film's name and the
# language guessed from it. The original is not touched; a file that is already proper UTF-8 is left alone.
function Convert-SubFiles {
    $sel = @($G.lvQueue.SelectedItems)
    if ($sel.Count -ne 1) { Gui-Msg (T 'Select one film in the queue first.'); return }
    $it = $sel[0]
    $film = [string]$it.Path
    $dir = Split-Path -Parent $film
    $base = [System.IO.Path]::GetFileNameWithoutExtension($film)
    $srcs = New-Object System.Collections.Generic.List[object]
    if ($G.lbSubs.SelectedIndex -ge 0) {
        $k = [int]$G.SubRows[$G.lbSubs.SelectedIndex]
        foreach ($x in @($it.SubTracks)) { if ([int]$x.Index -eq $k -and [bool]$x.Ext) { $srcs.Add(@([string]$x.File, [string]$x.Lang)) } }
    }
    if ($srcs.Count -eq 0) {
        $d = New-Object Microsoft.Win32.OpenFileDialog
        $d.Filter = (T 'Subtitle files') + ' (*.srt)|*.srt'
        $d.Multiselect = $true
        try { $d.InitialDirectory = $dir } catch { }
        if (-not $d.ShowDialog()) { return }
        foreach ($f in $d.FileNames) { $srcs.Add(@([string]$f, [string](Get-SubFileGuess $f).Lang)) }
    }
    $done = @(); $same = @(); $fail = @()
    foreach ($s in $srcs) {
        $src = [string]$s[0]
        $fx = Get-SubTextFix $src ([string]$s[1])
        if (-not $fx.Changed -or [string]$fx.Text -eq '') { $same += [System.IO.Path]::GetFileName($src); continue }
        $nm = [System.IO.Path]::GetFileName($src)
        $inDir = [string]::Equals((Split-Path -Parent $src).TrimEnd('\'), $dir.TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase)
        if ($inDir -and $nm.StartsWith($base + '.', [System.StringComparison]::OrdinalIgnoreCase)) {
            $dest = Join-Path $dir ([System.IO.Path]::GetFileNameWithoutExtension($nm) + '.utf8.srt')
        }
        else {
            $g = Get-SubFileGuess $src
            $dest = Get-SideSubPath $film ([string]$s[1]) ([bool]$g.Sdh) ([bool]$g.Forced) 'utf8'
        }
        try {
            [System.IO.File]::WriteAllText($dest, [string]$fx.Text, (New-Object System.Text.UTF8Encoding($true)))
            $done += ([System.IO.Path]::GetFileName($dest) + '  [' + $fx.Short + ']')
        }
        catch { $fail += ($nm + ': ' + $_.Exception.Message) }
    }
    try {
        [void](Update-SideSubs $it)
        $G.Loading = $true
        try { Fill-Subs $it -1 } finally { $G.Loading = $false }
        Update-TabMarks $it
        Save-Queue
    }
    catch { }
    $msg = @()
    if ($done.Count -gt 0) { $msg += ((T 'Saved in UTF-8 next to the film [the originals stay]:') + "`r`n" + ($done -join "`r`n")) }
    if ($same.Count -gt 0) { $msg += ((T 'Already proper UTF-8, nothing to convert:') + "`r`n" + ($same -join "`r`n")) }
    if ($fail.Count -gt 0) { $msg += ((T 'Could not write the converted file:') + "`r`n" + ($fail -join "`r`n")) }
    if ($msg.Count -gt 0) { Gui-Msg ($msg -join "`r`n`r`n") }
}

# rc13: the subtitle files next to a film looked for again. A kept file that is gone gives its place to
# the other read of the same track [.ocr / .ai] or to the picture track it was read from; a new file is
# listed, dropped. Returns @(gone, new).
function Update-SideSubs($it) {
    if ($null -eq $it -or [string]$it.Path -eq '') { return @(0, 0) }
    $old = @($it.SubTracks)
    $disc = @($old | Where-Object { -not [bool]$_.Ext })
    $side = @(Get-SideSubs ([string]$it.Path))
    $oldF = @{}; foreach ($x in $old) { if ([bool]$x.Ext) { $oldF[[string]$x.File] = 1 } }
    $newF = @{}; foreach ($x in $side) { $newF[[string]$x.File] = 1 }
    $gone = 0; $added = 0
    foreach ($f in $oldF.Keys) { if (-not $newF.ContainsKey($f)) { $gone++ } }
    foreach ($f in $newF.Keys) { if (-not $oldF.ContainsKey($f)) { $added++ } }
    if ($gone -eq 0 -and $added -eq 0) { return @(0, 0) }
    $all = @($disc) + @($side)
    $it.SubTracks = $all
    $ids = @{}; foreach ($x in $all) { $ids[[int]$x.Index] = $x }
    $list = New-Object System.Collections.ArrayList
    $def = [int]$it.SubDefault
    foreach ($k in @($it.SubKeep)) {
        $k = [int]$k
        if ($ids.ContainsKey($k)) { if (-not $list.Contains($k)) { [void]$list.Add($k) }; continue }
        $was = $null; foreach ($x in $old) { if ([int]$x.Index -eq $k) { $was = $x } }
        if ($null -eq $was) { continue }
        $put = $null
        foreach ($x in $side) {
            if ($null -eq $put -and [string]$x.Ocr -ne '' -and [string]$x.Lang -eq [string]$was.Lang -and [bool]$x.Sdh -eq [bool]$was.Sdh -and [bool]$x.Forced -eq [bool]$was.Forced -and -not $list.Contains([int]$x.Index) -and -not (@($it.SubKeep) -contains [int]$x.Index)) { $put = $x }
        }
        if ($null -eq $put) {
            foreach ($x in $disc) {
                if ($null -eq $put -and [string]$x.Codec -eq 'hdmv_pgs_subtitle' -and [string]$x.Lang -eq [string]$was.Lang -and [bool]$x.Sdh -eq [bool]$was.Sdh -and [bool]$x.Forced -eq [bool]$was.Forced -and -not $list.Contains([int]$x.Index) -and -not (@($it.SubKeep) -contains [int]$x.Index)) { $put = $x }
            }
        }
        if ($null -ne $put) {
            [void]$list.Add([int]$put.Index)
            if ($def -eq $k) { $def = [int]$put.Index }
        }
        elseif ($def -eq $k) { $def = -1 }
    }
    $it.SubKeep = @($list.ToArray() | ForEach-Object { [int]$_ })
    $it.SubDefault = $def
    return @($gone, $added)
}

# The Refresh button: every film in the queue
function Refresh-SideSubs {
    $gone = 0; $added = 0
    foreach ($it in @($G.Queue)) {
        try { $r = Update-SideSubs $it; $gone += [int]$r[0]; $added += [int]$r[1] } catch { }
    }
    $sel = @($G.lvQueue.SelectedItems)
    if ($sel.Count -eq 1) {
        $G.Loading = $true
        try { Fill-Subs $sel[0] -1 } finally { $G.Loading = $false }
        Update-TabMarks $sel[0]
    }
    if ($gone -gt 0 -or $added -gt 0) { try { Save-Queue } catch { } }
    Gui-Msg ((T 'Subtitle files looked for again: {0} gone, {1} new.') -f $gone, $added)
}

function Get-TopWindow {
    foreach ($w in @($G.AskWin, $G.PE.Win, $G.SW, $G.UW)) {
        if ($null -ne $w) { try { if ($w.IsVisible) { return $w } } catch { } }
    }
    return $G.Win
}

# Returns the text of the button pressed [the last one when the window is closed]; with -Input, $G.AskText holds the typed text
function Show-Ask([string]$title, [string]$text, [string[]]$buttons, $inputDefault = $null) {
    $owner = Get-TopWindow
    $w = Load-Xaml $AskXaml
    try { if ($null -ne $owner -and $owner.IsVisible) { $w.Owner = $owner } else { $w.WindowStartupLocation = 'CenterScreen' } } catch { }
    $w.Title = (T $title)
    $w.FindName('txtAskTitle').Text = (T $title)
    $w.FindName('txtAskText').Text = (T $text)
    $tb = $w.FindName('tbAsk')
    if ($null -ne $inputDefault) { $tb.Visibility = 'Visible'; $tb.Text = $inputDefault; $tb.SelectAll() }
    $wp = $w.FindName('wpAsk')
    $G.AskResult = $buttons[$buttons.Count - 1]
    for ($i = 0; $i -lt $buttons.Count; $i++) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = (T $buttons[$i])
        $b.Tag = $buttons[$i]
        $b.Margin = New-Object System.Windows.Thickness(8, 0, 0, 0)
        if ($i -eq 0) { $b.Style = $w.FindResource('AccentButton'); $b.IsDefault = $true }
        if ($i -eq $buttons.Count - 1 -and $buttons.Count -gt 1) { $b.IsCancel = $true }
        $b.Add_Click({ param($s, $e) $G.AskResult = [string]$s.Tag; $G.AskText = $G.AskWin.FindName('tbAsk').Text; $G.AskWin.Close() })
        [void]$wp.Children.Add($b)
    }
    $prev = $G.AskWin
    $G.AskWin = $w
    $w.Add_ContentRendered({ if ($G.AskWin.FindName('tbAsk').Visibility -eq 'Visible') { [void]$G.AskWin.FindName('tbAsk').Focus() } })
    [void]$w.ShowDialog()
    $G.AskWin = $prev
    return $G.AskResult
}

function Gui-Msg([string]$text) {
    [void](Show-Ask 'RazAV1' $text @('OK'))
}

function Get-ProfileByName([string]$name) {
    foreach ($p in $G.Profiles) { if ($p['name'] -eq $name) { return $p } }
    return $G.Profiles[0]
}

function Get-ProfileCrf($p, [int]$wf) {
    # blank = 0 = the encoder's own default
    $v = [string]$p['crf']
    if ($wf -eq 2 -or $wf -eq 5) { if ([string]$p['crf_tv'] -ne '') { $v = [string]$p['crf_tv'] } }
    if ($v.Trim() -eq '') { return 0 }
    return [int](To-Num $v)
}

# 1.1: a profile can set its own preset for the 4K workflows [6 and 7]; blank = the same as preset.
function Get-ProfilePreset($p, [int]$wf) {
    $v = ([string]$p['preset']).Trim()
    if (($wf -eq 6 -or $wf -eq 7) -and ([string]$p['preset_4k']).Trim() -ne '') { $v = ([string]$p['preset_4k']).Trim() }
    return $v
}

# 1.1 grain amount: percent of the removed grain put back. 1.1 kept a multiplier [1 to 8] in the same key.
$GrainStrengths = @('80', '100', '120', '150')
function Normalize-GrainStr($v) {
    $d = To-Num $v
    if ($d -lt 25 -or $d -gt 300) { return '100' }
    return ([math]::Round($d)).ToString($inv)
}

# 1.1: is this item's plan measured from the film's grain?
function Test-Measured($it) {
    return ($it.Mode -eq 2 -and $it.Denoiser -ne 'none' -and $it.KnlmAuto -eq '1' -and $it.Workflow -ne 5 -and $G.HasVs)
}

function Apply-ProfileToItem($it, $p) {
    $it.Profile = $p['name']
    $it.Mode = [int](To-Num $p['mode'])
    $it.Grain = [int](To-Num $p['grain'])
    $it.Crf = Get-ProfileCrf $p $it.Workflow
    $it.Denoiser = [string]$p['denoiser']
    $it.Encoder = [string]$p['encoder']
    $it.Crop = Get-AppDefault $p 'crop' 'DEF_CROP' $Choices.crop.Default
    $it.Preset = Get-ProfilePreset $p $it.Workflow
    $it.Keyint = ([string]$p['keyint']).Trim()
    $it.SvtParams = ([string]$p['svt_params']).Trim()
    $it.Resize = ([string]$p['resize']).Trim()
    $it.Tune = ([string]$p['tune']).Trim()
    $it.VBoost = ([string]$p['vboost']).Trim()
    $it.FilmGrain = ([string]$p['film_grain']).Trim()
    $it.GrainIso = ([string]$p['grain_iso']).Trim()
    $it.GrainStr = ([string]$p['grain_strength']).Trim()
    if ([string]$p['knlm_h'] -eq 'auto') { $it.KnlmAuto = '1' } else { $it.KnlmAuto = '0' }
    $it.KnlmScale = To-Num $p['knlm_scale']
    # 1.2.0: the list settings from the one table [$ItemChoices]
    foreach ($ic in $ItemChoices) { $it.($ic.Prop) = Get-Choice $ic.Key $p[$ic.Key] }
    if ((To-Num $p['luma_bias']) -ne 0 -or [string]$p['enable_qm'] -eq '1') { $it.DarkTune = '1' } else { $it.DarkTune = '0' }
    # file handling: the profile's value, or the app default from Settings when the profile leaves it blank
    $it.AudFormat = Get-AppDefault $p 'audio_format' 'DEF_AUDIO_FORMAT' $Choices.audio_format.Default
    $it.AudChannels = Get-AppDefault $p 'audio_channels' 'DEF_AUDIO_CHANNELS' $Choices.audio_channels.Default
    $it.AudNorm = Get-AppDefault $p 'audio_norm' 'DEF_AUDIO_NORM' $Choices.audio_norm.Default
    $it.AudLoud = Get-AppDefault $p 'audio_loudness' 'DEF_AUDIO_LOUDNESS' $Choices.audio_loudness.Default
    $it.AudDialog = Get-AppDefault $p 'audio_dialogue' 'DEF_AUDIO_DIALOGUE' $Choices.audio_dialogue.Default
    $it.AudSecond = Get-AppDefault $p 'audio_second' 'DEF_AUDIO_SECOND' $Choices.audio_second.Default
    $it.AudKbps = ([string]$p['audio_kbps']).Trim()
    $it.OutDir = Get-AppDefault $p 'out_dir' 'DEF_OUT_DIR' ''
    $it.OutName = Get-AppDefault $p 'out_name' 'DEF_OUT_NAME' $DefaultOutName
    $it.OutExists = Get-AppDefault $p 'out_exists' 'DEF_OUT_EXISTS' $Choices.out_exists.Default
    $keep = @()
    if ($p['subs'] -eq '1') { $keep = @(Get-DefaultSubKeep $it) }
    $it.SubKeep = $keep
    Normalize-Item $it
}

function Normalize-Item($it) {
    if ($it.Workflow -lt 1 -or $it.Workflow -gt 7) { $it.Workflow = 1 }
    if ($it.Mode -ne 2) { $it.Mode = 1 }
    if ($it.Workflow -eq 5) { $it.Mode = 1 }
    if ($it.Grain -lt 1 -or $it.Grain -gt 4) { $it.Grain = 3 }
    if ($it.Mode -eq 2 -and $it.Grain -eq 1) { $it.Grain = 2 }
    # GPU-only denoising. hqdn3d from older profiles and queues becomes KNLMeansCL; without VapourSynth
    # the encode stops with a clear reason instead of falling back.
    $it.Denoiser = Get-Choice 'denoiser' $it.Denoiser
    # 1.2.0: the list settings from the one table [$ItemChoices]
    foreach ($ic in $ItemChoices) { $it.($ic.Prop) = Get-Choice $ic.Key $it.($ic.Prop) }
    # the adaptive plan changes the denoise strength per scene, so it needs a denoiser
    if ($it.Denoiser -eq 'none') { $it.Mode = 1 }
    if ($it.Crf -lt 0 -or $it.Crf -gt 63) { $it.Crf = 30 }
    if (-not $EncoderDefs.Contains([string]$it.Encoder)) { $it.Encoder = 'mainline' }
    $it.Crop = Get-Choice 'crop' $it.Crop
    $it.AudFormat = Get-Choice 'audio_format' $it.AudFormat
    $it.AudChannels = Get-Choice 'audio_channels' $it.AudChannels
    $it.AudNorm = Get-Choice 'audio_norm' $it.AudNorm
    $it.AudLoud = Get-Choice 'audio_loudness' $it.AudLoud
    $it.AudDialog = Get-Choice 'audio_dialogue' $it.AudDialog
    $it.AudSecond = Get-Choice 'audio_second' $it.AudSecond
    if ([int]$it.AudioIdx2 -lt -2 -or [int]$it.AudioIdx2 -ge @($it.AudioTracks).Count) { $it.AudioIdx2 = -2 }
    $it.OutExists = Get-Choice 'out_exists' $it.OutExists
    if ([string]$it.OutName -eq '' -or -not (Test-OutName $it.OutName)) { $it.OutName = $DefaultOutName }
    $ak = 0
    if (-not ([int]::TryParse([string]$it.AudKbps, [ref]$ak) -and $ak -ge 32 -and $ak -le 1024)) { $it.AudKbps = '' }
    if ($it.Resize -ne '1920' -and $it.Resize -ne '1280') { $it.Resize = '' }
    $gi = 0
    if (-not ([int]::TryParse([string]$it.GrainIso, [ref]$gi) -and $gi -ge 25 -and $gi -le 25600)) { $it.GrainIso = '' }
    $it.GrainStr = Normalize-GrainStr $it.GrainStr
    if ([string]$it.KnlmAuto -ne '0') { $it.KnlmAuto = '1' }
    if ([string]$it.DarkTune -ne '1') { $it.DarkTune = '0' }
    $ks = To-Num $it.KnlmScale
    if ($ks -lt 0.3 -or $ks -gt 3.0) { $ks = 1.0 }
    $it.KnlmScale = $ks
    Update-ItemText $it
}

function Update-ItemText($it) {
    $it.WfText = $WfShort[$it.Workflow]
    if ($it.Mode -eq 2) {
        $it.GrainText = 'Adaptive ' + @('', '', 'light', 'medium', 'heavy')[$it.Grain]
        if ($it.GrainIso -ne '') { $it.GrainText = 'Adaptive ~ISO' + $it.GrainIso }
    }
    else {
        $it.GrainText = 'Static ' + @('', 'none', 'ISO200', 'ISO400', 'ISO800')[$it.Grain]
        if ($it.GrainIso -ne '' -and $it.Grain -gt 1) { $it.GrainText = 'Static ISO' + $it.GrainIso }
    }
    if ($it.Mode -eq 2 -and (Test-Measured $it)) { $it.GrainText = 'Adaptive measured' }
    if ($it.Grain -ge 2 -and [string]$it.GrainStr -ne '100') { $it.GrainText += ' ' + $it.GrainStr + '%' }
    $it.EncText = (Get-EncoderDef $it.Encoder).Short
    if ($it.Crf -eq 0) { $it.CrfText = 'default' } else { $it.CrfText = [string]$it.Crf }
    if ($it.Workflow -eq 5 -or $it.Denoiser -eq 'none') { $it.DnText = 'none' }
    else { $it.DnText = 'KNLM GPU' }
    $it.AudioText = 'none'
    foreach ($t in $it.AudioTracks) { if ($t.Index -eq $it.AudioIdx) { $it.AudioText = ('{0} {1}ch' -f $t.Lang, $t.Ch) } }
    if ($it.AudFormat -eq 'copy' -and $it.AudioText -ne 'none') { $it.AudioText += ' copy' }
    $i2 = Get-Audio2Idx $it
    if ($i2 -ge 0) { foreach ($t in $it.AudioTracks) { if ([int]$t.Index -eq $i2) { $it.AudioText += (' + {0}' -f $t.Lang) } } }
}

# 1.1.1-rc5: the second track the file will get [-1 = none]. AudioIdx2 -2 = the automatic pick.
function Get-Audio2Idx($it) {
    if ([string]$it.AudSecond -eq 'off' -or [string]$it.AudSecond -eq '') { return -1 }
    $i2 = [int]$it.AudioIdx2
    if ($i2 -eq -2) { $i2 = Get-SecondPick $it.AudioTracks ([int]$it.AudioIdx) }
    if ($i2 -eq [int]$it.AudioIdx) { return -1 }
    return $i2
}

function Get-WfNote($it) {
    $k = [string]$it.Info.Kind
    $wf = $it.Workflow
    $n = ''
    if ($wf -ne $it.Info.Suggest) { $n = ('Suggested for this file: workflow {0}. ' -f $it.Info.Suggest) }
    if ($k -eq 'SDR') {
        if ($wf -eq 4) { $n += 'The source is SDR, so workflow 4 runs as 3.' }
        if ($wf -eq 7) { $n += 'The source is SDR, so workflow 7 runs as 6.' }
    }
    else {
        if ($wf -eq 3) { $n += 'The source is HDR, so workflow 3 runs as 4.' }
        if ($wf -eq 6 -and $k -ne 'DV5') { $n += 'The source is HDR, so workflow 6 runs as 7.' }
        if (@(1, 2, 5) -contains $wf) { $n += 'HDR source in an SDR workflow: colours will look washed out.' }
        if ($k -eq 'DV5' -and ($wf -eq 7 -or $wf -eq 6)) { $n += 'Dolby Vision profile 5 cannot be kept as HDR10. Use workflow 4.' }
        if ($k -eq 'DV5' -and $wf -eq 4) { $n += 'Dolby Vision profile 5: the tonemap may give a colour tint.' }
    }
    return $n.Trim()
}

function New-QueueItem([string]$path) {
    $info = Get-SourceInfo $path
    $aud = Get-AudioTracks $path
    $subs = Get-SubTracks $path
    $it = New-Object PSObject -Property ([ordered]@{
            Path = $path; Name = [System.IO.Path]::GetFileName($path); Info = $info
            AudioTracks = $aud.Tracks; AudioIdx = [int]$aud.Pick; SubTracks = $subs; SubKeep = @(); SubDefault = -2
            Profile = ''; Workflow = [int]$info.Suggest; Mode = 1; Grain = 3; Crf = 30; Denoiser = 'knlm'; GrainStr = '2.8'
            Encoder = 'mainline'; Crop = 'auto'; Preset = ''; Keyint = ''; SvtParams = ''; Resize = ''; Tune = ''; VBoost = ''; FilmGrain = ''; GrainIso = ''
            KnlmAuto = '1'; KnlmScale = 1.0; DarkTune = '0'
            AudFormat = 'opus'; AudChannels = 'auto'; AudKbps = ''; AudNorm = '1'; AudLoud = '-18'; AudDialog = '2'; AudSecond = 'off'; AudioIdx2 = -2
            OutDir = ''; OutName = $DefaultOutName; OutExists = $Choices.out_exists.Default; SrcInfo = ''
            Status = 'Ready'; WfText = ''; GrainText = ''; DnText = ''; AudioText = ''; Quality = ''; EncText = ''; CrfText = ''
            SrcGB = 0.0; OutPath = ''; Logged = $false
        })
    # 1.2.0: the list settings and their defaults from the one table [$ItemChoices]
    foreach ($ic in $ItemChoices) { $it | Add-Member -NotePropertyName $ic.Prop -NotePropertyValue $Choices[$ic.Key].Default }
    try { $it.SrcGB = (Get-Item -LiteralPath $path).Length / 1GB } catch { }
    Apply-ProfileToItem $it (Get-ProfileByName $G.Cfg['DEFAULT_PROFILE'])
    return $it
}

function Update-Empty {
    if ($G.Queue.Count -eq 0) { $G.txtEmpty.Visibility = 'Visible' } else { $G.txtEmpty.Visibility = 'Collapsed' }
    if ($null -ne $G.hdrFiles) { Update-Strip }
    $saved = ''
    if ([double]$G.TotalSaved -gt 0.05) { $saved = '  -  saved so far: ' + (Format-Size $G.TotalSaved) }
    $G.txtSub.Text = ($AppVersion + '  -  {0} file(s) in the queue  -  drop films or folders onto the list' -f $G.Queue.Count) + $saved + [string]$G.UpdateNote
}

function Add-Paths([string[]]$paths) {
    $exts = @('.mkv', '.mp4', '.m4v', '.m2ts', '.ts', '.mov', '.avi', '.webm')
    $files = New-Object System.Collections.Generic.List[string]
    foreach ($p in $paths) {
        if (Test-Path -LiteralPath $p -PathType Container) {
            foreach ($f in @(Get-ChildItem -LiteralPath $p -File | Sort-Object Name)) {
                if (($exts -contains $f.Extension.ToLower()) -and ($f.Name -notmatch '_preview_reel|_temp_raw|_v[45]\.|_v\d+(\.\d+)*_(1080p|TVShow|4Kto1080p|HDRtoSDR|Anime|4K_)|_AV1_(1080p|TVShow|4Kto1080p|HDRtoSDR|Anime|4K_)')) { $files.Add($f.FullName) }
            }
        }
        elseif (Test-Path -LiteralPath $p -PathType Leaf) { $files.Add((Resolve-Path -LiteralPath $p).Path) }
    }
    $problems = New-Object System.Collections.Generic.List[string]
    $added = New-Object System.Collections.ArrayList
    # 1.1.1: a set of the queued paths instead of comparing every new file with the whole queue
    $inQueue = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($q in $G.Queue) { [void]$inQueue.Add([string]$q.Path) }
    Prefetch-Probes @($files | Where-Object { -not $_.Contains('!') -and -not $inQueue.Contains($_) })
    $k = 0
    foreach ($f in $files) {
        $k++
        if ($f.Contains('!')) { $problems.Add([System.IO.Path]::GetFileName($f) + '  [exclamation marks in names are not supported]'); continue }
        if (-not $inQueue.Add($f)) { continue }
        $G.txtStage.Text = ((T 'Reading file {0} of {1}: {2}') -f $k, $files.Count, [System.IO.Path]::GetFileName($f))
        Gui-Pump
        try {
            $it = New-QueueItem $f
            $G.Queue.Add($it)
            [void]$added.Add($it)
        }
        catch { $problems.Add([System.IO.Path]::GetFileName($f) + '  [' + $_.Exception.Message + ']') }
    }
    $G.txtStage.Text = (T 'Check the settings on the right, then press Start.')
    Update-Empty
    if ($added.Count -gt 0) {
        $G.lvQueue.SelectedItems.Clear()
        foreach ($a in $added) { [void]$G.lvQueue.SelectedItems.Add($a) }
    }
    if ($problems.Count -gt 0) { Gui-Msg ("These files were not added:`n`n" + ($problems -join "`n")) }
}

# ---------------------------------------------------------------------------------------------
# v1.0 stage 4: simple view, results, history, queue memory, diagnostics, About, app updates
# ---------------------------------------------------------------------------------------------
# $AppVersion and $AppRepo are set in av1_helper.ps1 [1.2.0: one place for the version]

# Quick quality choices of the simple view: CRF for Smaller / Balanced / Better
function Get-SimpleCrf([int]$wf, [int]$idx) {
    $films = @(34, 30, 26)
    $tv = @(30, 26, 22)
    if ($wf -eq 2 -or $wf -eq 5) { return $tv[$idx] }
    return $films[$idx]
}

# Simple view: only the Video tab [file, encoder, quality level], Audio and Subtitles.
# Panels tagged "adv" show in Advanced view only, "simple" in Simple view only.
function Set-TaggedVisibility($node, [bool]$simple) {
    foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($node)) {
        if ($c -isnot [System.Windows.DependencyObject]) { continue }
        if ($c -is [System.Windows.FrameworkElement]) {
            if ([string]$c.Tag -eq 'adv') { if ($simple) { $c.Visibility = 'Collapsed' } else { $c.Visibility = 'Visible' } }
            elseif ([string]$c.Tag -eq 'simple') { if ($simple) { $c.Visibility = 'Visible' } else { $c.Visibility = 'Collapsed' } }
        }
        Set-TaggedVisibility $c $simple
    }
}

function Apply-ViewMode {
    $simple = [bool]$G.Simple
    Set-TaggedVisibility $G.tabPages $simple
    foreach ($t in @($G.tabGrain, $G.tabPgAdv)) { if ($simple) { $t.Visibility = 'Collapsed' } else { $t.Visibility = 'Visible' } }
    if ($null -ne $G.tabPages.SelectedItem -and $G.tabPages.SelectedItem.Visibility -ne 'Visible') { $G.tabPages.SelectedItem = $G.tabVideo }
    if ($simple) { $G.spPlanTools.Visibility = 'Collapsed'; $G.btnSimple.Content = (T 'Advanced view') }
    else { $G.spPlanTools.Visibility = 'Visible'; $G.btnSimple.Content = (T 'Simple view') }
}

# ---- tabs: which settings differ from the profile, and putting a tab back ----
# 1.1.1: audio loudness targets [LUFS] and dialogue lifts [dB on the centre channel], with their names in the lists
$AudLouds = $Choices.audio_loudness.Values
$AudLoudNames = @('-16 LUFS  [loud, as before]', '-18 LUFS  [balanced]', '-20 LUFS  [quieter, most room for peaks]')
$AudDialogs = $Choices.audio_dialogue.Values
$AudDialogNames = @('Normal  [as mixed]', 'Clearer  [+2 dB centre]', 'Strong  [+4 dB centre]')
$AudSeconds = $Choices.audio_second.Values
$SceneCrfNames = @('Off  [one CRF for the whole film]', 'Smaller  [a little below the film''s typical quality]', 'Balanced  [every scene at the film''s typical quality]', 'Better  [a little above it]')
$AudSecondNames = @('Off  [one audio track]', 'Same as the main track  [Opus, loudness, dialogue]', 'Kept as it is  [copy, much bigger for lossless]')

$SectionKeys = @{
    video = @('Encoder', 'Crf', 'SceneCrf', 'Preset', 'Resize', 'Crop')
    grain = @('Mode', 'Grain', 'GrainIso', 'GrainStr', 'Denoiser', 'KnlmAuto', 'KnlmScale', 'KnlmD', 'KnlmA', 'KnlmProtect', 'KnlmRemove', 'KnlmAdapt', 'KnlmSkin', 'KnlmLowLight', 'GrainShape', 'GrainColor')
    adv   = @('Keyint', 'Tune', 'VBoost', 'FilmGrain', 'SceneKf', 'DarkTune', 'SvtParams')
    audio = @('AudFormat', 'AudChannels', 'AudKbps', 'AudNorm', 'AudLoud', 'AudDialog', 'AudSecond')
    output = @('OutDir', 'OutName', 'OutExists')
}

# The item as its profile would set it [a copy; the item itself is not touched]
function Get-ProfileTwin($it) {
    $twin = $it.PSObject.Copy()
    Apply-ProfileToItem $twin (Get-ProfileByName $it.Profile)
    return $twin
}

function Get-ChangedSections($it) {
    $out = @{ video = $false; grain = $false; adv = $false; audio = $false; output = $false }
    if ($null -eq $it) { return $out }
    $twin = Get-ProfileTwin $it
    foreach ($sec in @($SectionKeys.Keys)) {
        foreach ($k in $SectionKeys[$sec]) { if ([string]$it.$k -ne [string]$twin.$k) { $out[$sec] = $true } }
    }
    return $out
}

# rc13: the page tabs have a text block as their header [the same size as Files and Encoding]
function Set-TabHeader($tab, [string]$text) {
    if ($tab.Header -is [System.Windows.Controls.TextBlock]) { $tab.Header.Text = $text } else { $tab.Header = $text }
}

# rc13: the settings of the selected files are on their own pages; their file lists stay usable
function Set-DetailsEnabled([bool]$on) {
    foreach ($n in @('pgVideoBody', 'pgGrainBody', 'pgAudioBody', 'pgSubsBody', 'pgOutputBody', 'pgAdvBody')) { if ($null -ne $G[$n]) { $G[$n].IsEnabled = $on } }
}

function Update-TabMarks($it) {
    $ch = Get-ChangedSections $it
    $names = @{ video = @($G.tabVideo, 'VIDEO'); grain = @($G.tabGrain, 'DENOISE AND GRAIN'); adv = @($G.tabPgAdv, 'ADVANCED'); audio = @($G.tabAudio, 'AUDIO'); output = @($G.tabOutput, 'OUTPUT') }
    foreach ($sec in @($names.Keys)) {
        $tab = $names[$sec][0]
        if ($ch[$sec]) { Set-TabHeader $tab ((T $names[$sec][1]) + '  *'); $tab.ToolTip = (T 'Changed from the profile') + ' [' + $it.Profile + ']' }
        else { Set-TabHeader $tab (T $names[$sec][1]); $tab.ToolTip = $null }
    }
}

function Reset-Section([string]$sec) {
    Edit-Selected {
        param($it)
        $twin = Get-ProfileTwin $it
        foreach ($k in $SectionKeys[$sec]) { $it.$k = $twin.$k }
    }
}

function Get-ItemWarnings($it) {
    $w = @()
    if ($it.Crf -gt 45) { $w += (T 'CRF above 45 gives visibly low quality.') }
    $wf = [int]$it.Workflow
    $kind = [string]$it.Info.Kind
    if ($kind -ne '' -and $kind -ne 'SDR' -and $wf -ne 4 -and $wf -ne 7) { $w += (T 'HDR source on an SDR workflow: colours will look washed out. Use 4K HDR to SDR or 4K HDR10.') }
    if ($kind -eq 'SDR' -and ($wf -eq 4 -or $wf -eq 7)) { $w += (T 'This source is SDR; an HDR workflow does not fit it.') }
    if ([int]$it.Info.W -gt 0 -and [int]$it.Info.W -le 1920 -and ($wf -eq 3 -or $wf -eq 4 -or $wf -eq 6 -or $wf -eq 7)) { $w += (T 'This source is not 4K; a 4K workflow does not fit it.') }
    if ($it.GrainIso -ne '' -and $it.Mode -ne 2 -and $it.Grain -eq 1) { $w += (T 'Grain ISO has no effect while grain is set to none.') }
    $pp = Get-ProfileByName $it.Profile
    if ($null -ne $pp -and [string]$pp['stock'] -eq '1' -and $it.Denoiser -ne 'none') { $w += (T 'Stock profile with a denoiser: no longer the plain encoder defaults.') }
    $pv = 0
    if ([int]::TryParse([string]$it.Preset, [ref]$pv) -and $pv -lt 2) { $w += (T 'Presets below 2 are extremely slow: many hours for one film on most PCs.') }
    if ($it.Denoiser -ne 'none' -and -not $G.HasVs -and $it.Workflow -ne 5) { $w += (T 'GPU denoising needs VapourSynth [Setup and updates]; without it this file stops.') }
    if ($it.Encoder -ne 'mainline' -and (Get-EncoderExe $it.Encoder) -eq '') { $w += (Get-EncoderDef $it.Encoder).Name + ' is not installed yet [Setup and updates].' }
    if ([string]$it.SvtParams -ne '' -and (Test-UnsafeParams $it.SvtParams)) { $w += (T 'The extra options contain characters the engine cannot pass on.') }
    return ($w -join '  ')
}

# ---- history [logs\history.tsv, one line per finished file] ----
function Get-HistoryPath { return (Join-Path (Join-Path $G.Here 'logs') 'history.tsv') }

function Add-History($it, [double]$outGB, [string]$took, [string]$quality, [string]$outPath, [string]$fps = '') {
    try {
        $hp = Get-HistoryPath
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $hp) | Out-Null
        if (-not (Test-Path -LiteralPath $hp)) { [System.IO.File]::WriteAllText($hp, "date`tfile`tsource_gb`toutput_gb`tsaved_pct`ttime`tquality`tencoder`tprofile`toutput`tfps`r`n") }
        $srcGB = [double]$it.SrcGB
        $pct = 0
        if ($srcGB -gt 0) { $pct = [math]::Round(100.0 * (1.0 - $outGB / $srcGB)) }
        $line = @((Get-Date -Format 'yyyy-MM-dd HH:mm'), $it.Name, $srcGB.ToString('0.00', $inv), $outGB.ToString('0.00', $inv), [string]$pct, $took, $quality, (Get-EncoderDef $it.Encoder).Name, $it.Profile, $outPath, $fps) -join "`t"
        [System.IO.File]::AppendAllText($hp, $line + "`r`n")
    }
    catch { Write-LogFile 'errors.log' ('history: ' + $_.Exception.Message) }
}

function Read-History {
    $rows = New-Object System.Collections.Generic.List[object]
    $hp = Get-HistoryPath
    if (-not (Test-Path -LiteralPath $hp)) { return , $rows }
    $lines = [System.IO.File]::ReadAllLines($hp)
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $f = $lines[$i].Split("`t")
        if ($f.Count -lt 10) { continue }
        $srcGB = To-Num $f[2]; $outGB = To-Num $f[3]
        $fpsText = ''
        if ($f.Count -ge 11 -and $f[10].Trim() -ne '') { $fpsText = $f[10].Trim() + ' fps' }
        $rows.Add((New-Object PSObject -Property ([ordered]@{
                        Date = $f[0]; File = $f[1]; SrcText = $srcGB.ToString('0.00', $inv) + ' GB'; OutText = $outGB.ToString('0.00', $inv) + ' GB'
                        SavedText = $f[4] + ' %'; Time = $f[5]; Quality = $f[6]; Encoder = $f[7]; Profile = $f[8]; Output = $f[9]; SavedGB = ($srcGB - $outGB); Speed = $fpsText
                    })))
    }
    return , $rows
}

function Format-Size([double]$gb) {
    if ($gb -ge 1024) { return ($gb / 1024).ToString('0.00', $inv) + ' TB' }
    return $gb.ToString('0.0', $inv) + ' GB'
}

function Get-TotalSaved {
    $t = 0.0
    foreach ($r in (Read-History)) { $t += [double]$r.SavedGB }
    return $t
}

$HistoryXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="History" Width="1260" Height="640" MinWidth="760" MinHeight="400" WindowStartupLocation="CenterOwner"
        Background="#000000" Foreground="#D6DAE1" FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True">
  <Window.Resources>
{{RES}}
  </Window.Resources>
  <Grid Margin="16">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <StackPanel>
      <TextBlock Text="HISTORY" FontSize="18" FontWeight="Bold" Foreground="#5B9BF0"/>
      <TextBlock x:Name="txtHistTotal" Foreground="#8A919C" Margin="0,2,0,12" TextWrapping="Wrap"/>
    </StackPanel>
    <Border Grid.Row="1" Style="{StaticResource Card}" Padding="8">
      <ListView x:Name="lvHist" SelectionMode="Single" Background="Transparent" BorderThickness="0" Foreground="#D6DAE1">
        <ListView.View>
          <GridView>
            <GridViewColumn Header="DATE" Width="120" DisplayMemberBinding="{Binding Date}"/>
            <GridViewColumn Header="FILE" Width="280" DisplayMemberBinding="{Binding File}"/>
            <GridViewColumn Header="SOURCE" Width="80" DisplayMemberBinding="{Binding SrcText}"/>
            <GridViewColumn Header="AV1" Width="80" DisplayMemberBinding="{Binding OutText}"/>
            <GridViewColumn Header="SAVED" Width="64" DisplayMemberBinding="{Binding SavedText}"/>
            <GridViewColumn Header="TIME" Width="70" DisplayMemberBinding="{Binding Time}"/>
            <GridViewColumn Header="SPEED" Width="76" DisplayMemberBinding="{Binding Speed}"/>
            <GridViewColumn Header="QUALITY" Width="190" DisplayMemberBinding="{Binding Quality}"/>
            <GridViewColumn Header="ENCODER" Width="120" DisplayMemberBinding="{Binding Encoder}"/>
            <GridViewColumn Header="PROFILE" Width="130" DisplayMemberBinding="{Binding Profile}"/>
          </GridView>
        </ListView.View>
      </ListView>
    </Border>
    <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="btnHistOpen" Content="Open folder"/>
      <Button x:Name="btnHistPlay" Content="Play"/>
      <Button x:Name="btnHistClose" Style="{StaticResource AccentButton}" Content="Close" Margin="0"/>
    </StackPanel>
  </Grid>
</Window>
'@

function Show-History {
    $w = Load-Xaml $HistoryXaml
    $w.Owner = $G.Win
    $G.HW = $w
    $rows = Read-History
    $rows.Reverse()
    $w.FindName('lvHist').ItemsSource = $rows
    $tot = 0.0
    foreach ($r in $rows) { $tot += [double]$r.SavedGB }
    $w.FindName('txtHistTotal').Text = ('{0} files encoded, {1} saved in total.' -f $rows.Count, (Format-Size $tot))
    $w.FindName('btnHistOpen').Add_Click({
            $r = $G.HW.FindName('lvHist').SelectedItem
            if ($null -ne $r -and (Test-Path -LiteralPath $r.Output)) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"' + $r.Output + '"') }
        })
    $w.FindName('btnHistPlay').Add_Click({
            $r = $G.HW.FindName('lvHist').SelectedItem
            if ($null -ne $r -and (Test-Path -LiteralPath $r.Output)) { Start-Process -FilePath $r.Output }
        })
    $w.FindName('btnHistClose').Add_Click({ $G.HW.Close() })
    [void]$w.ShowDialog()
}

# ---- queue memory [queue.json next to the program] ----
# 1.2.0: plus the list settings of the one table [$ItemChoices]
$QueueKeys = @('Path', 'Profile', 'Workflow', 'Mode', 'Grain', 'Crf', 'Denoiser', 'Encoder', 'Crop', 'Preset', 'Keyint', 'SvtParams', 'Resize', 'Tune', 'VBoost', 'FilmGrain', 'GrainIso', 'GrainStr', 'KnlmAuto', 'KnlmScale', 'DarkTune', 'AudFormat', 'AudChannels', 'AudKbps', 'AudNorm', 'AudLoud', 'AudDialog', 'AudSecond', 'SubDefault', 'OutDir', 'OutName', 'OutExists', 'AudioIdx', 'AudioIdx2')
$QueueKeys += @($ItemChoices | ForEach-Object { $_.Prop })

function Save-Queue {
    try {
        $list = @()
        foreach ($it in $G.Queue) {
            if ($it.Status -like 'Done*') { continue }
            $o = [ordered]@{}
            foreach ($k in $QueueKeys) { $o[$k] = $it.$k }
            $o['SubKeep'] = (@($it.SubKeep) -join ',')
            $list += (New-Object PSObject -Property $o)
        }
        $qp = Join-Path $G.Here 'queue.json'
        $cp = Join-Path $G.Here 'probe_cache.json'
        if ($list.Count -eq 0) {
            Remove-Item -LiteralPath $qp -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $cp -Force -ErrorAction SilentlyContinue
            return
        }
        [System.IO.File]::WriteAllText($qp, (ConvertTo-Json -InputObject @($list) -Depth 3))
        # 1.1.1: what ffprobe said about the queued files, so the next start does not read them again
        try {
            $keep = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($it in $G.Queue) { [void]$keep.Add((New-Object System.IO.FileInfo([string]$it.Path)).FullName) }
            $entries = New-Object System.Collections.Generic.List[object]
            foreach ($key in @($script:ProbeCache.Keys)) {
                if ($keep.Contains($key.Split('|')[0])) {
                    $r = $script:ProbeCache[$key]
                    $entries.Add((New-Object PSObject -Property @{ K = $key; O = [string]$r.Out; E = [string]$r.Err }))
                }
            }
            [System.IO.File]::WriteAllText($cp, (ConvertTo-Json -InputObject @($entries.ToArray()) -Depth 3 -Compress))
        }
        catch { }
    }
    catch { Write-LogFile 'errors.log' ('queue save: ' + $_.Exception.Message) }
}

function Restore-Queue {
    $qp = Join-Path $G.Here 'queue.json'
    if (-not (Test-Path -LiteralPath $qp)) { return }
    try {
        $saved = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($qp)))
        # 1.1.1: unchanged files come back from the saved ffprobe answers; the rest are read several at a time
        $cp = Join-Path $G.Here 'probe_cache.json'
        if (Test-Path -LiteralPath $cp) {
            try {
                foreach ($e in @(ConvertFrom-Json ([System.IO.File]::ReadAllText($cp)))) {
                    if ($null -ne $e -and [string]$e.K -ne '') { $script:ProbeCache[[string]$e.K] = New-Object PSObject -Property @{ Out = [string]$e.O; Err = [string]$e.E; Code = 0 } }
                }
            }
            catch { }
        }
        $G.txtNow.Text = (T 'Restoring the queue from last time...')
        Prefetch-Probes @($saved | ForEach-Object { [string]$_.Path } | Where-Object { $_ -ne '' -and (Test-Path -LiteralPath $_) })
        $n = 0
        foreach ($o in $saved) {
            if (-not (Test-Path -LiteralPath ([string]$o.Path))) { continue }
            $G.txtNow.Text = (T 'Restoring the queue from last time...')
            Gui-Pump
            $it = New-QueueItem ([string]$o.Path)
            foreach ($k in $QueueKeys) { if ($k -ne 'Path' -and $null -ne $o.$k) { $it.$k = $o.$k } }
            $it.SubKeep = @(([string]$o.SubKeep).Split(',') | Where-Object { $_ -ne '' } | ForEach-Object { [int]$_ })
            Normalize-Item $it
            $G.Queue.Add($it)
            $n++
        }
        if ($n -gt 0) { $G.txtNow.Text = ((T 'Restored {0} file(s) from last time') -f $n) } else { $G.txtNow.Text = (T 'Idle') }
        Update-Empty
    }
    catch { Write-LogFile 'errors.log' ('queue restore: ' + $_.Exception.Message) }
}

function Move-Selected([int]$dir) {
    $sel = @($G.lvQueue.SelectedItems)
    if ($sel.Count -eq 0) { return }
    $idx = @($sel | ForEach-Object { $G.Queue.IndexOf($_) } | Sort-Object)
    if ($dir -gt 0) { [array]::Reverse($idx) }
    foreach ($i in $idx) {
        $j = $i + $dir
        if ($j -lt 0 -or $j -ge $G.Queue.Count) { continue }
        if ($sel -contains $G.Queue[$j]) { continue }
        $G.Queue.Move($i, $j)
    }
    foreach ($x in $sel) { [void]$G.lvQueue.SelectedItems.Add($x) }
}

# ---- free space: final file + temporary video and audio, per output drive ----
function Test-QueueSpace($items) {
    $need = @{}
    foreach ($it in $items) {
        try {
            $root = [System.IO.Path]::GetPathRoot($it.Path)
            $gb = (Get-Item -LiteralPath $it.Path).Length / 1GB
            if (-not $need.ContainsKey($root)) { $need[$root] = 2.0 }
            $need[$root] += $gb * 0.35
        }
        catch { }
    }
    $msgs = @()
    foreach ($root in $need.Keys) {
        try {
            $free = (New-Object System.IO.DriveInfo($root)).AvailableFreeSpace / 1GB
            if ($free -lt $need[$root]) { $msgs += ('{0} has {1} GB free; these encodes may need about {2} GB.' -f $root, [math]::Round($free, 1), [math]::Round($need[$root], 1)) }
        }
        catch { }
    }
    return ($msgs -join "`n")
}

# ---- diagnostics for bug reports ----
function Get-Diagnostics {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('RazAV1 ' + $AppVersion + ' diagnostics, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
    try { [void]$sb.AppendLine('Windows: ' + [System.Environment]::OSVersion.VersionString + ', PowerShell ' + $PSVersionTable.PSVersion) } catch { }
    try { [void]$sb.AppendLine('CPU: ' + (Get-CimInstance Win32_Processor | Select-Object -First 1).Name + ', ' + [Environment]::ProcessorCount + ' threads') } catch { }
    try { foreach ($v in @(Get-CimInstance Win32_VideoController)) { [void]$sb.AppendLine('GPU: ' + $v.Name + ' [driver ' + $v.DriverVersion + ']') } } catch { }
    $st = Get-ComponentStatus
    [void]$sb.AppendLine('ffmpeg: ' + $st.Ffmpeg)
    [void]$sb.AppendLine('VapourSynth: ' + $st.Vs + ' | ready: ' + $G.HasVs + ' ' + $G.VsNote)
    [void]$sb.AppendLine('SVT-AV1: ' + $st.Svt)
    [void]$sb.AppendLine('SVT-AV1-Essential: ' + $st.Ess)
    [void]$sb.AppendLine('SVT-AV1-HDR: ' + $st.Hdr)
    [void]$sb.AppendLine('Grain tables: ' + $st.Tables)
    [void]$sb.AppendLine('Build tools: ' + (Get-ToolsText))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Settings:')
    # the values in use: portable bin, vs and tables folders replace what config.txt says
    $eff = Get-EffectiveConfig $G.Here
    $raw = Get-Config $G.Here
    foreach ($k in $raw.Keys) {
        if ($k -match 'LAYOUT') { continue }
        $v = [string]$raw[$k]
        if ($eff.Contains($k) -and [string]$eff[$k] -ne $v) { $v = [string]$eff[$k] + '   [config.txt says ' + $raw[$k] + ', not used]' }
        [void]$sb.AppendLine('  ' + $k + '=' + $v)
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Queue:')
    foreach ($it in $G.Queue) { [void]$sb.AppendLine(('  {0} | {1} | {2} | {3} | CRF {4} | {5} | {6}' -f $it.Name, (Get-EncoderDef $it.Encoder).Name, $it.Profile, $it.WfText, $it.CrfText, $it.DnText, $it.Status)) }
    $selNow = @($G.lvQueue.SelectedItems)
    if ($selNow.Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('Command for the selected file:')
        try { foreach ($ln in (Get-CommandText $selNow[0]).Split("`n")) { [void]$sb.AppendLine('  ' + $ln.TrimEnd()) } } catch { }
    }
    foreach ($lf in @(@('Engine output', $G.EngineLog, 60), @('setup.log', (Join-Path $G.Here 'logs\setup.log'), 30), @('errors.log', (Join-Path $G.Here 'logs\errors.log'), 30))) {
        if ([string]$lf[1] -ne '' -and (Test-Path -LiteralPath $lf[1])) {
            [void]$sb.AppendLine('')
            [void]$sb.AppendLine('Last lines of ' + $lf[0] + ':')
            foreach ($l in @(Get-Content -LiteralPath $lf[1] -Tail ([int]$lf[2]) -Encoding UTF8)) { [void]$sb.AppendLine('  ' + $l) }
        }
    }
    return $sb.ToString()
}

# ---- About and app updates ----
function Show-About {
    $repo = 'not published yet'
    if ($AppRepo -ne '') { $repo = 'github.com/' + $AppRepo }
    $t = "Version $AppVersion`n`nEncodes films and series to AV1 with SVT-AV1 and its forks, with GPU denoising, grain plans and quality scores.`n`n" +
    "Licence: MIT. The encoders, ffmpeg, VapourSynth and the plugins are separate programs by their own authors, downloaded from their official sources; see THIRD_PARTY_NOTICES.md. Grain tables: generator ported from libaom [BSD], tuned with AV1 - The Super Doc by BlueSwordM [github.com/BlueSwordM/AV1-The-Super-Doc].`n`nRepository: $repo"
    $btns = @('Credits', 'Close')
    if ($AppRepo -ne '') { $btns = @('Open repository', 'Credits', 'Close') }
    $newVer = ''
    if ($AppRepo -ne '') {
        $newVer = Get-AppUpdate
        if ($newVer -ne '') { $t += "`n`nVersion $newVer is out."; $btns = @('Update now') + $btns }
        else { $t += "`n`nThis is the newest version." }
    }
    $r = Show-Ask 'About RazAV1' $t $btns
    if ($r -eq 'Update now') { Update-App }
    elseif ($r -eq 'Open repository') { Start-Process ('https://github.com/' + $AppRepo) }
    elseif ($r -eq 'Credits') {
        $n = Join-Path $G.Here 'THIRD_PARTY_NOTICES.md'
        if (Test-Path -LiteralPath $n) { Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $n + '"') }
    }
}

# 1.2.1: release notes are Markdown on GitHub; the update question shows them as plain text [headings as
# lines, bullets as dots, no ** or `, a link as its text, tables left out]
function ConvertTo-PlainNotes([string]$md) {
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($ln in ($md -replace "`r", '') -split "`n") {
        $t = $ln.TrimEnd()
        if ($t -match '^\s*\|') { continue }
        $t = $t -replace '^\s{0,3}#{1,6}\s*', ''
        $t = $t -replace '^(\s*)[\*\-\+]\s+', ('$1' + [char]0x2022 + ' ')
        $t = $t -replace '\*\*|__|`', ''
        $t = $t -replace '\[([^\]]+)\]\([^\)]+\)', '$1'
        if ($t -eq '' -and $out.Count -gt 0 -and $out[$out.Count - 1] -eq '') { continue }
        $out.Add($t)
    }
    return (($out -join "`n").Trim())
}

function Get-AppUpdate {
    if ($AppRepo -eq '') { return '' }
    try {
        $rel = Get-WebJson ('https://api.github.com/repos/' + $AppRepo + '/releases/latest')
        $m = [regex]::Match([string]$rel.tag_name, '(\d+\.\d+\.\d+)')
        if ($m.Success -and (Test-AppNewer $AppVersion $m.Groups[1].Value)) { return $m.Groups[1].Value }
    }
    catch { }
    return ''
}

# ---- self-update [only when $AppRepo is set] ----
# Downloads the newest release zip, checks it, then a small cmd script waits for this window to close,
# backs up the program files, copies the new ones over them and starts the program again.
# Never touched: bin, vs, tables, logs, settings [av1_config.ini], queue.json, your own profiles.
# The built-in profiles are replaced [the old ones are in the backup]; save your changes under your own name.
function Update-App {
    if ($G.Running) { Gui-Msg 'Update after the encode has finished.'; return }
    try {
        $rel = Get-WebJson ('https://api.github.com/repos/' + $AppRepo + '/releases/latest')
        $ver = ([regex]::Match([string]$rel.tag_name, '(\d+\.\d+\.\d+)')).Groups[1].Value
        $asset = $null
        foreach ($a in @($rel.assets)) { if ([string]$a.name -match '(?i)\.zip$') { $asset = $a; break } }
        if ($null -eq $asset) { throw 'The release has no .zip file attached.' }
        $notes = ConvertTo-PlainNotes ([string]$rel.body)
        if ($notes.Length -gt 1500) { $notes = $notes.Substring(0, 1500) + ' ...' }
        if ($notes -eq '') { $notes = '[no release notes]' }
        $ans = Show-Ask ('Update to ' + $ver) ("What is new:`n`n" + $notes + "`n`nThe program closes, updates itself and opens again. Your encoders, VapourSynth, AI OCR, grain tables, settings, queue and your own profiles stay. A backup of the old version goes into the _update_backup folder.") @('Update', 'Cancel')
        if ($ans -ne 'Update') { return }
        $tmp = Join-Path $env:TEMP ('av1me_update_' + (Get-Random))
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        $zip = Join-Path $tmp ([string]$asset.name)
        $G.txtNow.Text = (T 'Downloading') + ' ' + $ver + ' ...'
        Gui-Pump
        $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
        $r = Invoke-Native $curl @('-sL', '--fail', '--max-time', '300', '-A', 'RazAV1', '-o', $zip, [string]$asset.browser_download_url)
        if ($r.Code -ne 0 -or -not (Test-Path -LiteralPath $zip)) { throw 'The download failed.' }
        $x = Join-Path $tmp 'x'
        Expand-Zip $zip $x
        $root = $null
        foreach ($c in @($x) + @(Get-ChildItem -LiteralPath $x -Directory | ForEach-Object { $_.FullName })) {
            if ((Test-Path -LiteralPath (Join-Path $c 'av1_helper.ps1')) -and (Test-Path -LiteralPath (Join-Path $c 'master_encode.bat')) -and (Test-Path -LiteralPath (Join-Path $c 'RazAV1.cmd')) -and (Test-Path -LiteralPath (Join-Path $c 'lib\core.ps1'))) { $root = $c; break }
        }
        if ($null -eq $root) { throw 'The zip does not contain the program files.' }
        $bk = Join-Path $G.Here ('_update_backup\' + $AppVersion + '_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
        $cmdPath = Join-Path $tmp 'update.cmd'
        $lines = @(
            '@echo off',
            'title Updating RazAV1 to ' + $ver,
            'echo Updating RazAV1 to ' + $ver + ' - waiting for the window to close...',
            ':wait',
            ('tasklist /fi "PID eq {0}" 2>nul | find "{0}" >nul && (timeout /t 1 /nobreak >nul & goto :wait)' -f $PID),
            'echo Backing up the current version...',
            ('robocopy "{0}" "{1}" /E /XD bin vs ai tess ocr_learn logs tables _work _update_backup /XF av1_config.ini queue.json /NFL /NDL /NJH /NJS >nul' -f $G.Here, $bk),
            'echo Copying the new version...',
            ('robocopy "{0}" "{1}" /E /XD bin vs ai tess logs _work ocr_learn /XF av1_config.ini queue.json *.tbl /NFL /NDL /NJH /NJS' -f $root, $G.Here),
            'if errorlevel 8 goto :failed',
            'echo Done.',
            ('start "" "{0}"' -f (Join-Path $G.Here 'RazAV1.cmd')),
            'exit /b 0',
            ':failed',
            'echo The copy failed. Putting the old version back...',
            ('robocopy "{0}" "{1}" /E /NFL /NDL /NJH /NJS' -f $bk, $G.Here),
            'pause'
        )
        [System.IO.File]::WriteAllLines($cmdPath, [string[]]$lines)
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList ('/c "' + $cmdPath + '"') -WindowStyle Minimized
        $G.Win.Close()
    }
    catch { Gui-Msg ('The update did not work: ' + $_.Exception.Message + "`n`nYou can download it yourself from github.com/" + $AppRepo + '/releases.') }
}

# ---- window icon, drawn at start [no icon file needed] ----
function New-AppIcon {
    try {
        $dv = New-Object System.Windows.Media.DrawingVisual
        $dc = $dv.RenderOpen()
        $bg = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString((Theme-Hex '#1F5FBF')))
        $dc.DrawRoundedRectangle($bg, $null, (New-Object System.Windows.Rect(0, 0, 64, 64)), 14, 14)
        $tf = New-Object System.Windows.Media.Typeface('Segoe UI Black')
        $ft = New-Object System.Windows.Media.FormattedText('AV1', [System.Globalization.CultureInfo]::InvariantCulture, [System.Windows.FlowDirection]::LeftToRight, $tf, 26, [System.Windows.Media.Brushes]::White)
        $dc.DrawText($ft, (New-Object System.Windows.Point(((64 - $ft.Width) / 2), ((64 - $ft.Height) / 2))))
        $dc.Close()
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap(64, 64, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($dv)
        $bmp.Freeze()
        return $bmp
    }
    catch { return $null }
}

# Saves the first selected file's settings as a new .profile, based on its current profile
# File handling [crop, audio]: a profile can set it; when it leaves it blank, Settings > Defaults decides.
function Get-AppDefault($p, [string]$key, [string]$cfgKey, [string]$fallback) {
    $v = ([string]$p[$key]).Trim()
    if ($v -ne '') { return $v }
    $c = ''
    if ($null -ne $G -and $null -ne $G.Cfg) { $c = ([string]$G.Cfg[$cfgKey]).Trim() }
    if ($c -ne '') { return $c }
    return $fallback
}

# CRF choices for the file's kind of source, plus Custom
function Fill-CrfPick($it) {
    $G.cbCrfPick.Items.Clear()
    $wf = [int]$it.Workflow
    $vals = @((Get-SimpleCrf $wf 2), (Get-SimpleCrf $wf 1), (Get-SimpleCrf $wf 0))
    $kind = 'films'
    if ($wf -eq 2 -or $wf -eq 5) { $kind = 'series and anime' }
    # [T 'films'] [T 'series and anime']
    $G.CrfVals = @($vals[0], $vals[1], $vals[2], -1)
    [void]$G.cbCrfPick.Items.Add(((T '{0} - more detail') -f $vals[0]))
    [void]$G.cbCrfPick.Items.Add(((T '{0} - recommended for {1}') -f $vals[1], (T $kind)))
    [void]$G.cbCrfPick.Items.Add(((T '{0} - smaller files') -f $vals[2]))
    [void]$G.cbCrfPick.Items.Add((T 'Custom  [type a number]'))
    $i = [array]::IndexOf([int[]]$vals, [int]$it.Crf)
    if ($i -lt 0) { $i = 3 }
    $G.cbCrfPick.SelectedIndex = $i
}

# Source and Command are filled only when their tab is open [ffprobe and the log cost a moment]
function Fill-LazyTab($it) {
    if ($null -eq $it) { return }
    if ($G.tabPages.SelectedItem -ne $G.tabPgAdv) { return }
    if ($G.tabDetails.SelectedItem -eq $G.tabSource) { $G.tbSrcInfo.Text = Get-SourceDetails $it }
    if ($G.tabDetails.SelectedItem -eq $G.tabCommand) { $G.tbCmd.Text = Get-CommandText $it }
}

# ---- Output tab ----
function Test-OutName([string]$n) {
    if ($n.Trim() -eq '') { return $false }
    return ($n -notmatch '[\\/:*?"<>|%!^&]')
}

# The engine's own name tags, so the preview matches the real file name
function Get-OutTags($it) {
    $res = @('', '1080p', 'TVShow', '4Kto1080p', 'HDRtoSDR_4Kto1080p', 'Anime', '4K_SDR', '4K_HDR10')[[int]$it.Workflow]
    if ([string]$it.Info.Kind -eq 'HLG' -and $it.Workflow -eq 7) { $res = '4K_HLG' }
    $w = [int]$it.Info.W
    if ($it.Resize -eq '1280' -and $w -gt 1280 -and $it.Workflow -ne 4) { $res += '_720p' }
    if ($it.Resize -eq '1920' -and $w -gt 1920 -and $it.Workflow -ne 4 -and $it.Workflow -ne 3) { $res += '_1080p' }
    $grain = 'Digital'
    if ($it.Grain -ge 2) {
        $grain = 'ISO' + @(0, 0, 200, 400, 800)[[int]$it.Grain]
        if ($it.GrainIso -ne '') { $grain = 'ISO' + $it.GrainIso }
    }
    elseif ([string]$it.FilmGrain -ne '' -and [string]$it.FilmGrain -ne '0') { $grain = 'FG' + $it.FilmGrain }
    if ($it.Mode -eq 2 -and $it.Grain -ge 2 -and $it.Workflow -ne 5 -and $it.Denoiser -ne 'none') { $grain = 'Adaptive' }
    return @($res, $grain)
}

function Get-OutPreview($it) {
    $t = Get-OutTags $it
    $n = [string]$it.OutName
    $n = $n.Replace('{name}', [System.IO.Path]::GetFileNameWithoutExtension($it.Path)).Replace('{res}', $t[0]).Replace('{grain}', $t[1])
    $n = $n.Replace('{encoder}', (Get-EncoderDef $it.Encoder).Name).Replace('{crf}', [string]$it.Crf)
    $dir = [string]$it.OutDir
    if ($dir -eq '') { $dir = [System.IO.Path]::GetDirectoryName($it.Path) }
    return (Join-Path $dir ($n + '.mkv'))
}

# ---- Source tab: one ffprobe call per file, kept on the item ----
function Get-SourceDetails($it) {
    if ([string]$it.SrcInfo -ne '') { return $it.SrcInfo }
    $ffprobe = Get-Tool 'ffprobe'
    $j = Get-Json (Invoke-Native $ffprobe @('-v', 'error', '-show_format', '-show_streams', '-of', 'json', $it.Path))
    $sb = New-Object System.Text.StringBuilder
    if ($null -eq $j) { return 'ffprobe could not read this file.' }
    $fm = $j.format
    $dur = To-Num $fm.duration
    [void]$sb.AppendLine(('File:      {0}' -f $it.Path))
    [void]$sb.AppendLine(('Container: {0}' -f [string]$fm.format_long_name))
    [void]$sb.AppendLine(('Length:    {0}   size {1}   overall {2:0} kb/s' -f (Format-Dur $dur), (Format-Size ((To-Num $fm.size) / 1GB)), ((To-Num $fm.bit_rate) / 1000)))
    [void]$sb.AppendLine('')
    foreach ($st in @($j.streams)) {
        $lang = ''
        $title = ''
        $bps = To-Num $st.bit_rate
        if ($null -ne $st.tags) {
            if ($st.tags.language) { $lang = [string]$st.tags.language }
            if ($st.tags.title) { $title = Clean-Text ([string]$st.tags.title) }
            if ($bps -le 0 -and $st.tags.BPS) { $bps = To-Num $st.tags.BPS }
            if ($bps -le 0 -and $st.tags.'BPS-eng') { $bps = To-Num $st.tags.'BPS-eng' }
        }
        $line = ('#{0,-2} {1,-10} {2,-12}' -f [int]$st.index, [string]$st.codec_type, [string]$st.codec_name)
        if ($st.codec_type -eq 'video') {
            $line += (' {0}x{1}  {2}  {3}  {4}/{5}/{6}' -f $st.width, $st.height, [string]$st.pix_fmt, [string]$st.r_frame_rate, [string]$st.color_primaries, [string]$st.color_transfer, [string]$st.color_space)
            if ($null -ne $st.side_data_list) {
                foreach ($sd in @($st.side_data_list)) {
                    if ([string]$sd.side_data_type -match 'DOVI') { $line += ('  Dolby Vision profile ' + [string]$sd.dv_profile) }
                }
            }
        }
        elseif ($st.codec_type -eq 'audio') { $line += (' {0} ch {1}  {2} Hz' -f $st.channels, [string]$st.channel_layout, [string]$st.sample_rate) }
        if ($lang -ne '') { $line += ('  [' + $lang + ']') }
        if ($bps -gt 0) { $line += ('  {0:0} kb/s' -f ($bps / 1000)) }
        if ($title -ne '') { $line += ('  "' + $title + '"') }
        if ($null -ne $st.disposition) {
            if ([int]$st.disposition.default -eq 1) { $line += '  default' }
            if ([int]$st.disposition.forced -eq 1) { $line += '  forced' }
        }
        [void]$sb.AppendLine($line)
    }
    # HDR10 mastering data sits on the first frame
    try {
        $fj = Get-Json (Invoke-Native $ffprobe @('-v', 'error', '-select_streams', 'v:0', '-read_intervals', '%+#1', '-show_frames', '-show_entries', 'frame=side_data_list', '-of', 'json', $it.Path))
        if ($null -ne $fj -and $null -ne $fj.frames) {
            foreach ($fr in @($fj.frames)) {
                foreach ($sd in @($fr.side_data_list)) {
                    if ([string]$sd.side_data_type -match 'Mastering') { [void]$sb.AppendLine(''); [void]$sb.AppendLine(('HDR10 mastering: max {0} min {1} nits' -f [string]$sd.max_luminance, [string]$sd.min_luminance)) }
                    if ([string]$sd.side_data_type -match 'Content light') { [void]$sb.AppendLine(('HDR10 light level: MaxCLL {0}  MaxFALL {1}' -f [string]$sd.max_content, [string]$sd.max_average)) }
                    if ([string]$sd.side_data_type -match 'HDR10\+|HDR Dynamic') { [void]$sb.AppendLine('HDR10+ dynamic metadata present') }
                }
            }
        }
    }
    catch { }
    $it.SrcInfo = $sb.ToString()
    return $it.SrcInfo
}

# ---- Command tab: what the engine will run, built from the file's settings ----
function Get-CommandText($it) {
    $p = Get-ProfileByName $it.Profile
    $d = Get-EncoderDef $it.Encoder
    $o = @()
    if ([string]$it.Preset -ne '') { $o += ('--preset ' + $it.Preset) }
    if ($it.Crf -gt 0) { $o += ('--crf ' + $it.Crf) }
    $stock = ([string]$p['stock'] -eq '1')
    if ($it.Tune -ne '') { $o += ('--tune ' + $it.Tune) } elseif (-not $stock) { $o += '--tune 0' }
    if ($it.Keyint -ne '') { $o += ('--keyint ' + $it.Keyint) } elseif (-not $stock) { $o += '--keyint [workflow default]' }
    if (-not $stock) { $o += '--enable-overlays 1' }
    if ($it.VBoost -eq '0') { $o += '--enable-variance-boost 0' }
    elseif ($it.VBoost -ne '') { $o += ('--enable-variance-boost 1 --variance-boost-strength ' + $it.VBoost) }
    elseif (-not $stock) { $o += '--enable-variance-boost 1 --variance-boost-strength [profile]' }
    if (-not $stock) { $o += '--scd 1 --tile-columns 1 --tile-rows 0 --lp 0' }
    $o += '[colour and HDR flags read from the source]'
    $dt = Get-DarkTuneValues $it $p
    if ($dt[0] -ne '0') { $o += ('--luminance-qp-bias ' + $dt[0]) }
    if ($dt[1] -eq '1') { $o += ('--enable-qm 1 --qm-min ' + $dt[2]) }
    if ([string]$p['sharpness'] -ne '' -and [string]$p['sharpness'] -ne '0') { $o += ('--sharpness ' + $p['sharpness']) }
    if ($it.SvtParams -ne '') { $o += $it.SvtParams }
    if ($it.Grain -ge 2) {
        if ($it.Mode -eq 2) { $o += ('--film-grain 1 --film-grain-denoise 0 --fgs-table "[timed table from the grain plan, ' + $it.GrainStr + '% of the removed grain]"') }
        else { $o += ('--film-grain 1 --film-grain-denoise 0 --fgs-table "[photon noise table, ' + (Get-OutTags $it)[1] + ' at ' + $it.GrainStr + '% for the output size]"') }
    }
    elseif ([string]$it.FilmGrain -ne '' -and [string]$it.FilmGrain -ne '0') { $o += ('--film-grain ' + $it.FilmGrain) }
    if ($it.SceneKf -eq '1') { $o += '--force-key-frames [scene cut frames]' }
    if ([string]$it.SceneCrf -ne 'off') { $o += ('[per-scene CRF ' + $it.SceneCrf + ': --crf ' + ([int]$it.Crf - 3) + ' to ' + ([int]$it.Crf + 3) + ' chunk by chunk]') }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('VIDEO  ' + $d.Name)
    [void]$sb.AppendLine('  ' + (Get-EncoderExe $it.Encoder) + ' -i stdin [y4m, 10-bit] -b out.ivf')
    [void]$sb.AppendLine('  ' + ($o -join ' '))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('PICTURE')
    $crop = 'crop: none'
    if ($it.Crop -ne 'off') { $crop = 'crop: found by scanning the whole film' }
    $dn = 'denoise: none'
    if ($it.Denoiser -ne 'none') {
        if (Test-Measured $it) { $dn = 'denoise: VapourSynth KNLMeansCL on the GPU, level per scene from its measured grain [' + $it.KnlmRemove + '% removed' + $(if ([string]$it.KnlmAdapt -ne '0') { ', +/-' + $it.KnlmAdapt + ' per scene' } else { '' }) + '] x' + ([double]$it.KnlmScale).ToString('0.0#', $inv) }
        else { $dn = 'denoise: VapourSynth KNLMeansCL on the GPU, levels 0-9 = h ' + (Get-LadderText ([double]$it.KnlmScale)) }
        $dn += ', d=' + $it.KnlmD + ' a=' + $it.KnlmA
        if ($it.KnlmProtect -eq '1') { $dn += ', detail protection' }
        if ($it.KnlmSkin -eq '1') { $dn += ', skin protection' }
        if ($it.KnlmLowLight -eq '1') { $dn += ', low-light protection' }
        if ($it.KnlmAuto -eq '1') { $dn += ', grain shape ' + $it.GrainShape + ', colour grain ' + $it.GrainColor }
    }
    if ($it.Workflow -eq 4 -and $it.Denoiser -ne 'none') { $dn = 'HDR to SDR tonemap [Hable] in VapourSynth, ' + $dn }
    elseif ($it.Workflow -eq 4) { $dn = 'HDR to SDR tonemap [Hable] in ffmpeg, ' + $dn }
    if ($it.Mode -eq 2 -and $it.Grain -ge 2) { $dn += ', per scene from the grain plan' }
    [void]$sb.AppendLine('  ' + $crop)
    [void]$sb.AppendLine('  ' + $dn)
    if ($it.Resize -ne '') { [void]$sb.AppendLine('  scale down to ' + $it.Resize + ' wide [lanczos]') }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('AUDIO  track ' + $it.AudioIdx)
    if ($it.AudFormat -eq 'copy') { [void]$sb.AppendLine('  ffmpeg -map 0:a:' + $it.AudioIdx + ' -c:a copy') }
    else {
        $lay = @{ auto = '5.1 [or the source layout when smaller]'; keep = 'the source layout'; stereo = 'stereo' }[[string]$it.AudChannels]
        $br = 'automatic by channels'
        if ($it.AudKbps -ne '') { $br = $it.AudKbps + 'k' }
        $af = 'aformat=channel_layouts=' + $lay
        if ($it.AudDialog -ne '0') { $af += ',centre channel +' + $it.AudDialog + ' dB [dialogue]' }
        if ($it.AudNorm -eq '1') {
            [void]$sb.AppendLine('  pass 1: ffmpeg -af "' + $af + ',ebur128"  [measures the loudness of the whole track]')
            $af += ',volume=[' + $it.AudLoud + ' LUFS minus the measured loudness]dB,aresample=192000,alimiter=limit=-3dBFS'
        }
        [void]$sb.AppendLine('  ffmpeg -map 0:a:' + $it.AudioIdx + ' -c:a libopus -b:a ' + $br + ' -vbr on -frame_duration:a 20 -af "' + $af + ',aresample=48000"')
    }
    $i2 = Get-Audio2Idx $it
    if ($i2 -ge 0) {
        if ([string]$it.AudSecond -eq 'copy' -or $it.AudFormat -eq 'copy') { [void]$sb.AppendLine('  second track: ffmpeg -map 0:a:' + $i2 + ' -c:a copy  [not the default track]') }
        else { [void]$sb.AppendLine('  second track: ffmpeg -map 0:a:' + $i2 + '  [the same steps as above, its own channels and loudness; not the default track]') }
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('FILE')
    [void]$sb.AppendLine('  ffmpeg mux: video + audio + chapters' + @('', ' + subtitles and fonts')[[int](@($it.SubKeep).Count -gt 0)])
    [void]$sb.AppendLine('  ' + (Get-OutPreview $it))
    $last = ''
    if ([string]$it.OutPath -ne '') { $last = [System.IO.Path]::ChangeExtension($it.OutPath, '.log') }
    if ($last -ne '' -and (Test-Path -LiteralPath $last)) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('LAST ENCODE  [from ' + $last + ']')
        foreach ($ln in [System.IO.File]::ReadAllLines($last)) {
            if ($ln -match '^(SVT-AV1|Encoder|Denoise|Audio|Video|Grain|Crop):') { [void]$sb.AppendLine('  ' + $ln) }
        }
    }
    else {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('Values in [brackets] are decided during the encode. After it, the exact settings from the log are shown here.')
    }
    return $sb.ToString()
}

# One line that says what a profile [as set on this file] does
function Get-ProfileSummary($it) {
    $parts = @()
    $parts += (Get-EncoderDef $it.Encoder).Name
    $q = @()
    if ($it.Crf -gt 0) { $q += ('CRF ' + $it.Crf) } else { $q += 'CRF default' }
    if ([string]$it.Preset -ne '') { $q += ('preset ' + $it.Preset) } else { $q += 'preset default' }
    $parts += ($q -join ', ')
    if ($it.Denoiser -ne 'none') {
        $d = 'GPU denoise'
        if ($it.KnlmAuto -eq '1') { $d += ' calibrated' } else { $d += ' fixed' }
        if ([double]$it.KnlmScale -ne 1.0) { $d += ' x' + ([double]$it.KnlmScale).ToString('0.0#', $inv) }
        $parts += $d
    }
    elseif ($it.Denoiser -eq 'none') { $parts += 'no denoise' }
    else { $parts += 'CPU denoise' }
    $parts += ('grain ' + $it.GrainText.ToLower())
    if ($it.DarkTune -eq '1') { $parts += 'dark-scene tuning' }
    if ([string]$it.SceneCrf -ne 'off') { $parts += ('per-scene CRF ' + $it.SceneCrf) }
    if ($it.Crop -eq 'off') { $parts += 'no crop' } else { $parts += 'auto crop' }
    if ($it.AudFormat -eq 'copy') { $parts += 'audio kept as it is' }
    else {
        $a = 'Opus ' + @{ auto = 'up to 5.1'; keep = 'same channels'; stereo = 'stereo' }[[string]$it.AudChannels]
        if ($it.AudKbps -ne '') { $a += ' ' + $it.AudKbps + 'k' }
        if ($it.AudNorm -eq '1') { $a += ', loudness ' + $it.AudLoud + ' LUFS' }
        if ($it.AudDialog -ne '0') { $a += ', dialogue +' + $it.AudDialog + ' dB' }
        $parts += $a
    }
    if ([string]$it.AudSecond -eq 'same') { $parts += 'second audio track, same processing' }
    if ([string]$it.AudSecond -eq 'copy') { $parts += 'second audio track kept as it is' }
    return ($parts -join '  |  ')
}

# ---- v1 switches: GPU denoise strength, dark-scene tuning ----
$KnlmScales = @(0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.2, 1.35, 1.5, 1.75, 2.0)

# @(luma_bias, enable_qm, qm_min) for an item: the profile's values when it has them, otherwise the RAZ ones
function Get-DarkTuneValues($it, $p) {
    if ($it.DarkTune -ne '1') { return @('0', '0', [string]$p['qm_min']) }
    $lb = [string]$p['luma_bias']
    if ((To-Num $lb) -eq 0) { $lb = '10' }
    $qmMin = '2'
    if ([string]$p['enable_qm'] -eq '1') { $qmMin = [string]$p['qm_min'] }
    return @($lb, '1', $qmMin)
}

function Save-ItemAsProfile {
    $sel = @($G.lvQueue.SelectedItems)
    if ($sel.Count -eq 0) { return }
    $it = $sel[0]
    $r = Show-Ask 'Save as profile' 'Name for the new profile. It is saved in the profiles folder and appears in the profile list.' @('Save', 'Cancel') ($it.Profile + ' custom')
    if ($r -ne 'Save') { return }
    $name = (([string]$G.AskText) -replace '[\\/:*?"<>|!%&()^=\[\]]', '').Trim()
    if ($name -eq '') { Gui-Msg 'That name has no usable characters.'; return }
    $path = Join-Path (Join-Path $G.Here 'profiles') ($name + '.profile')
    if (Test-Path -LiteralPath $path) {
        if ((Show-Ask 'Save as profile' ('A profile called "' + $name + '" already exists. Replace it?') @('Replace', 'Cancel')) -ne 'Replace') { return }
    }
    $p = Get-ProfileByName $it.Profile
    $v = [ordered]@{}
    foreach ($k in $ProfileDefaults.Keys) { if ($k -ne 'name') { $v[$k] = [string]$p[$k] } }
    $v['description'] = ('Saved from the window on ' + (Get-Date -Format 'yyyy-MM-dd') + ', based on ' + $it.Profile + '.')
    $v['encoder'] = $it.Encoder; $v['denoiser'] = $it.Denoiser; $v['mode'] = [string]$it.Mode; $v['grain'] = [string]$it.Grain
    $v['crop'] = $it.Crop; $v['preset'] = $it.Preset; $v['keyint'] = $it.Keyint; $v['svt_params'] = $it.SvtParams
    if ($it.Workflow -eq 6 -or $it.Workflow -eq 7) { $v['preset'] = ([string]$p['preset']).Trim(); $v['preset_4k'] = $it.Preset }
    $v['resize'] = $it.Resize; $v['tune'] = $it.Tune; $v['vboost'] = $it.VBoost; $v['film_grain'] = $it.FilmGrain
    $v['grain_iso'] = $it.GrainIso; $v['grain_strength'] = $it.GrainStr
    foreach ($ic in $ItemChoices) { $v[$ic.Key] = [string]$it.($ic.Prop) }
    if ($it.KnlmAuto -eq '1') { $v['knlm_h'] = 'auto' } else { $v['knlm_h'] = 'fixed' }
    $v['knlm_scale'] = ([double]$it.KnlmScale).ToString('0.0##', $inv)
    $dt = Get-DarkTuneValues $it $p
    $v['luma_bias'] = $dt[0]; $v['enable_qm'] = $dt[1]; $v['qm_min'] = $dt[2]
    $v['audio_format'] = $it.AudFormat; $v['audio_channels'] = $it.AudChannels; $v['audio_kbps'] = $it.AudKbps; $v['audio_norm'] = $it.AudNorm
    $v['audio_loudness'] = $it.AudLoud; $v['audio_dialogue'] = $it.AudDialog; $v['audio_second'] = $it.AudSecond
    $v['out_dir'] = $it.OutDir; $v['out_name'] = $it.OutName; $v['out_exists'] = $it.OutExists
    $crf = ''
    if ($it.Crf -gt 0) { $crf = [string]$it.Crf }
    if ($it.Workflow -eq 2 -or $it.Workflow -eq 5) { $v['crf_tv'] = $crf } else { $v['crf'] = $crf }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Saved by RazAV1. Edit any value in Notepad; lines starting with # are ignored.')
    foreach ($k in $v.Keys) { $lines.Add($k + '=' + $v[$k]) }
    [System.IO.File]::WriteAllLines($path, $lines.ToArray())
    $G.Profiles = Get-Profiles $G.Here
    $G.Loading = $true
    try {
        $G.cbProfile.Items.Clear()
        foreach ($pp in $G.Profiles) { [void]$G.cbProfile.Items.Add($pp['name']) }
    }
    finally { $G.Loading = $false }
    foreach ($x in $sel) { $x.Profile = $name }
    Show-Details
    Gui-Msg ('Saved as "' + $name + '". Pick it from the profile list for any file, or make it the default in Settings.')
}

# First start of a new install: plain AV1 or the tuned pipeline as the default profile
function Ask-FirstChoice {
    $raw = Get-Config $G.Here
    if ([string]$raw['FIRST_CHOICE'] -ne '' -or [string]$raw['SETUP_SHOWN'] -eq '1') { return }
    $txt = "How should new files be set up? You can change this any time [Settings > Default profile], and every file can still be changed on its own.`n`n" +
    "Tuned: RAZ Triangle. Crop scan, per-scene denoising on the GPU, grain tables, extra bits for dark scenes. Best for grainy Blu-ray films.`n`n" +
    "Plain: SVT-AV1 with its own defaults. Nothing added, nothing removed."
    $r = Show-Ask 'Welcome to RazAV1' $txt @('Tuned [RAZ Triangle]', 'Plain AV1 [SVT-AV1 stock]')
    $prof = 'RAZ Triangle'
    if ($r -like 'Plain*') { $prof = 'SVT-AV1 stock' }
    Set-ConfigValue 'DEFAULT_PROFILE' $prof
    Set-ConfigValue 'FIRST_CHOICE' $prof
    if ($prof -eq 'SVT-AV1 stock') { Set-ConfigValue 'UI_SIMPLE' '1'; $G.Simple = $true; Apply-ViewMode }
    $G.Cfg['DEFAULT_PROFILE'] = $prof
}

# Encoder dropdown: every known encoder, with its installed version or 'not installed'
function Fill-Encoders {
    $G.Loading = $true
    try {
        $G.cbEncoder.Items.Clear()
        foreach ($id in $EncoderDefs.Keys) {
            $d = $EncoderDefs[$id]
            $exe = Get-EncoderExe $id
            $v = 'not installed'
            if ($exe -ne '') { $v = Get-SvtVersion $exe; if ($v -eq '') { $v = 'installed' } }
            [void]$G.cbEncoder.Items.Add(('{0}  [{1}]' -f $d.Name, $v))
        }
    }
    finally { $G.Loading = $false }
}

function Fill-Grain([int]$mode) {
    $G.cbGrain.Items.Clear()
    $src = $GrainStatic
    if ($mode -eq 2) { $src = $GrainAdaptive }
    foreach ($grainName in $src) { [void]$G.cbGrain.Items.Add((T $grainName)) }
}

# rc11: all tracks kept, a text file next to the film in the place of the picture track it was made from
# [with Image subtitles on text only] or just before it
function Get-DefaultSubKeep($it) {
    $keep = New-Object System.Collections.ArrayList
    $tr = @($it.SubTracks)
    foreach ($t in $tr) {
        if ([bool]$t.Ext) { continue }
        $side = $null
        if ([string]$t.Codec -eq 'hdmv_pgs_subtitle') { $side = Find-SideSubFor $tr $t }
        if ($null -ne $side -and -not $keep.Contains([int]$side.Index)) {
            [void]$keep.Add([int]$side.Index)
            if ([string]$it.SubOcr -eq 'replace') { continue }
        }
        [void]$keep.Add([int]$t.Index)
    }
    foreach ($t in $tr) {
        if (-not [bool]$t.Ext -or $keep.Contains([int]$t.Index)) { continue }
        # rc13: one read of a track is enough [.ai before .ocr]; the other stays in the list, dropped
        $twin = $false
        if ([string]$t.Ocr -ne '') {
            foreach ($x in $tr) { if ([bool]$x.Ext -and [string]$x.Ocr -ne '' -and $keep.Contains([int]$x.Index) -and [string]$x.Lang -eq [string]$t.Lang -and [bool]$x.Sdh -eq [bool]$t.Sdh -and [bool]$x.Forced -eq [bool]$t.Forced) { $twin = $true } }
        }
        if (-not $twin) { [void]$keep.Add([int]$t.Index) }
    }
    return @($keep.ToArray() | ForEach-Object { [int]$_ })
}

# ---- Subtitles tab: kept tracks first, in the chosen order, then the dropped ones ----
function Fill-Subs($it, [int]$selectSrc, [bool]$withDefault = $true) {
    $G.SubRows = @()
    $G.lbSubs.Items.Clear()
    $kept = @($it.SubKeep)
    $n = 0
    foreach ($k in $kept) {
        $t = $null
        foreach ($x in $it.SubTracks) { if ($x.Index -eq $k) { $t = $x } }
        if ($null -eq $t) { continue }
        $n++
        $line = ('KEEP {0,2}.  {1}' -f $n, $t.Display)
        if (([string]$t.Display -match 'hdmv_pgs_subtitle') -and [string]$it.SubOcr -ne 'off' -and $null -eq (Find-SideSubFor @($it.SubTracks) $t)) { $line += '   ' + (T '-> text [OCR]') }
        if ([int]$it.SubDefault -eq [int]$k) { $line += '   <- on by default' }
        [void]$G.lbSubs.Items.Add($line)
        $G.SubRows += [int]$k
    }
    foreach ($t in $it.SubTracks) {
        if ($kept -contains $t.Index) { continue }
        [void]$G.lbSubs.Items.Add(('drop      ' + $t.Display))
        $G.SubRows += [int]$t.Index
    }
    if ($selectSrc -ge 0) { $G.lbSubs.SelectedIndex = [array]::IndexOf([int[]]$G.SubRows, $selectSrc) }
    if (-not $withDefault) { return }
    $G.cbSubDefault.Items.Clear()
    [void]$G.cbSubDefault.Items.Add((T 'As on the disc'))
    [void]$G.cbSubDefault.Items.Add((T 'None  [off until you turn one on]'))
    $G.SubDefRows = @(-2, -1)
    foreach ($k in $kept) {
        foreach ($x in $it.SubTracks) {
            if ($x.Index -eq $k) { [void]$G.cbSubDefault.Items.Add($x.Display); $G.SubDefRows += [int]$k }
        }
    }
    $di = [array]::IndexOf([int[]]$G.SubDefRows, [int]$it.SubDefault)
    if ($di -lt 0) { $di = 0 }
    $G.cbSubDefault.SelectedIndex = $di
}

function Edit-Subs([scriptblock]$change) {
    $sel = @($G.lvQueue.SelectedItems)
    if ($sel.Count -ne 1 -or $G.lbSubs.SelectedIndex -lt 0) { return }
    $it = $sel[0]
    $src = [int]$G.SubRows[$G.lbSubs.SelectedIndex]
    $list = New-Object System.Collections.ArrayList
    foreach ($k in @($it.SubKeep)) { [void]$list.Add([int]$k) }
    & $change $list $src
    $it.SubKeep = @($list.ToArray() | ForEach-Object { [int]$_ })
    if ([int]$it.SubDefault -ge 0 -and -not (@($it.SubKeep) -contains [int]$it.SubDefault)) { $it.SubDefault = -1 }
    $G.Loading = $true
    try { Fill-Subs $it $src } finally { $G.Loading = $false }
    Update-TabMarks $it
}

function Show-Details {
    $sel = @($G.lvQueue.SelectedItems)
    $G.Loading = $true
    try {
        if ($sel.Count -eq 0) {
            Set-DetailsEnabled $false
            $G.txtSource.Text = (T 'No file selected')
            $G.txtWarn.Text = ''
            $G.txtNote.Text = ''
            $G.txtPlan.Text = ''
            $G.btnPlan.IsEnabled = $false
            Update-TabMarks $null
            return
        }
        Set-DetailsEnabled (-not $G.Running)
        $it = $sel[0]
        $det = 'Detected as: ' + ($WfShort[[int]$it.Info.Suggest]) + '.'
        if ($sel.Count -gt 1) { $G.txtSource.Text = ('{0} files selected - changes apply to all of them.  First: {1}' -f $sel.Count, $it.Info.Text) }
        else { $G.txtSource.Text = $it.Info.Text + '  ' + $det }
        $G.txtWarn.Text = Get-ItemWarnings $it
        $qi = -1
        for ($q = 0; $q -lt 3; $q++) { if ($it.Crf -eq (Get-SimpleCrf $it.Workflow $q)) { $qi = $q } }
        $G.cbSimpleQ.SelectedIndex = $qi
        $G.txtNote.Text = Get-WfNote $it
        $G.cbProfile.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]@($G.Profiles | ForEach-Object { $_['name'] }), [string]$it.Profile))
        $p = Get-ProfileByName $it.Profile
        $G.txtProfile.Text = [string]$p['description']
        $ids = @($EncoderDefs.Keys)
        $G.cbEncoder.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$ids, [string]$it.Encoder))
        $ed = Get-EncoderDef $it.Encoder
        $et = $ed.About
        if ((Get-EncoderExe $ed.Id) -eq '') { $et = 'Not installed yet: Setup and updates > Build latest.  ' + $et }
        if ([string]$p['stock'] -eq '1') { $et += '  This profile passes only what you set here; the encoder decides the rest.' }
        $G.txtEncoder.Text = $et
        $G.cbCrop.SelectedIndex = [int]($it.Crop -eq 'off')
        $G.cbResize.SelectedIndex = [array]::IndexOf([string[]]@('', '1920', '1280'), [string]$it.Resize)
        $G.cbResize.IsEnabled = ($it.Workflow -ne 4)
        $G.cbWorkflow.SelectedIndex = $it.Workflow - 1
        $G.cbMode.SelectedIndex = $it.Mode - 1
        $G.cbMode.IsEnabled = ($it.Workflow -ne 5 -and $it.Denoiser -ne 'none')
        Fill-Grain $it.Mode
        if ($it.Mode -eq 2) { $G.cbGrain.SelectedIndex = $it.Grain - 2 } else { $G.cbGrain.SelectedIndex = $it.Grain - 1 }
        $G.txtPlan.Text = Get-PlanText $it
        $G.btnPlan.IsEnabled = (Test-Path -LiteralPath (Join-Path (Get-PlanDir $it) 'plan.csv'))
        $G.btnAnalyse.IsEnabled = ($it.Workflow -ne 5)
        $G.cbDenoiser.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.denoiser.Values, [string]$it.Denoiser))
        $G.cbDenoiser.IsEnabled = ($it.Workflow -ne 5)
        if ($it.Denoiser -eq 'none') { $G.txtDnNote.Text = (T 'No denoising. Static mode only; the grain choice then just picks a grain table [or none].') }
        elseif (-not $G.HasVs) { $G.txtDnNote.Text = (T 'VapourSynth is not ready, so this file cannot be denoised and the encode will stop. Install it in Setup and updates, or set the denoiser to None.') + ' ' + $G.VsNote }
        elseif ($it.Workflow -eq 5) { $G.txtDnNote.Text = (T 'Anime gets no denoising.') }
        elseif ($it.Denoiser -ne 'none') {
            if (Test-Measured $it) { $G.txtDnNote.Text = (T 'Runs on your GPU. The film''s grain is measured first: every scene gets the strength that removes about 80% of its own grain [clean scenes get little or none], and the grain put back is what was removed.') }
            else { $G.txtDnNote.Text = (T 'Runs on your GPU. Levels 0-9 are fixed strengths:') + ' ' + (Get-LadderText ([double]$it.KnlmScale)) + '.' }
        }
        if ($it.Crf -eq 0) { $G.tbCrf.Text = '' } else { $G.tbCrf.Text = [string]$it.Crf }
        $G.cbSceneCrf.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.scene_crf.Values, [string]$it.SceneCrf))
        $G.tbPreset.Text = [string]$it.Preset
        $G.tbKeyint.Text = [string]$it.Keyint
        $G.tbTune.Text = [string]$it.Tune
        $G.tbVboost.Text = [string]$it.VBoost
        $G.tbFilmGrain.Text = [string]$it.FilmGrain
        $G.cbGrainIso.SelectedIndex = 0
        if ($it.GrainIso -ne '') { $G.cbGrainIso.SelectedIndex = 1 + [array]::IndexOf([int[]]$IsoLadder, (Snap-Iso ([int]$it.GrainIso))) }
        $G.cbGrainIso.IsEnabled = -not ($it.Mode -ne 2 -and $it.Grain -eq 1) -and -not (Test-Measured $it)
        $G.cbGrain.IsEnabled = -not (Test-Measured $it)
        $G.chkProtect.IsChecked = ($it.KnlmProtect -eq '1')
        $G.chkSkin.IsChecked = ($it.KnlmSkin -eq '1')
        $G.chkLowLight.IsChecked = ($it.KnlmLowLight -eq '1')
        $G.cbGrainShape.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$GrainShapes, [string]$it.GrainShape))
        $G.cbGrainShape.IsEnabled = ($it.KnlmAuto -eq '1' -and $it.Grain -ge 2)
        $G.cbGrainColor.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.grain_color.Values, [string]$it.GrainColor))
        $G.cbGrainColor.IsEnabled = ($it.KnlmAuto -eq '1' -and $it.Grain -ge 2)
        $G.cbKnlmRemove.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices['knlm_remove'].Values, [string]$it.KnlmRemove))
        $G.cbKnlmRemove.IsEnabled = ($it.KnlmAuto -eq '1')
        $G.cbKnlmAdapt.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices['knlm_adapt'].Values, [string]$it.KnlmAdapt))
        $G.cbKnlmAdapt.IsEnabled = ($it.KnlmAuto -eq '1')
        $gsi = 0
        $gsb = 99.0
        for ($q = 0; $q -lt $GrainStrengths.Count; $q++) {
            $dd = [math]::Abs((To-Num $GrainStrengths[$q]) - (To-Num $it.GrainStr))
            if ($dd -lt $gsb) { $gsb = $dd; $gsi = $q }
        }
        $G.cbGrainStr.SelectedIndex = $gsi
        $G.cbGrainStr.IsEnabled = ($it.Grain -ge 2)
        $G.chkSceneKf.IsChecked = ($it.SceneKf -eq '1')
        $G.chkDarkTune.IsChecked = ($it.DarkTune -eq '1')
        $G.chkKnlmAuto.IsChecked = ($it.KnlmAuto -eq '1')
        $ki = 0
        $kbest = 99.0
        for ($q = 0; $q -lt $KnlmScales.Count; $q++) {
            $dd = [math]::Abs([double]$KnlmScales[$q] - [double]$it.KnlmScale)
            if ($dd -lt $kbest) { $kbest = $dd; $ki = $q }
        }
        $G.cbKnlmScale.SelectedIndex = $ki
        $G.cbKnlmD.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices['knlm_d'].Values, [string]$it.KnlmD))
        $G.cbKnlmA.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices['knlm_a'].Values, [string]$it.KnlmA))
        $G.spKnlm.IsEnabled = ($it.Denoiser -ne 'none' -and $G.HasVs -and $it.Workflow -ne 5)
        $G.cbAudFormat.SelectedIndex = [int]($it.AudFormat -eq 'copy')
        $G.cbAudChannels.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.audio_channels.Values, [string]$it.AudChannels))
        $G.tbAudKbps.Text = [string]$it.AudKbps
        $G.chkAudNorm.IsChecked = ($it.AudNorm -eq '1')
        $G.cbAudLoud.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$AudLouds, [string]$it.AudLoud))
        $G.cbAudLoud.IsEnabled = ($it.AudNorm -eq '1')
        $G.cbAudDialog.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$AudDialogs, [string]$it.AudDialog))
        $G.spAudOpus.IsEnabled = ($it.AudFormat -ne 'copy')
        if ($it.AudFormat -eq 'copy') { $G.txtAudNote.Text = (T 'The track goes into the new file untouched. Lossless tracks [TrueHD, DTS-HD MA] are 2-6 GB on a film, so the file gets much bigger.') }
        else { $G.txtAudNote.Text = (T 'Encoded while the video encodes, so it adds no time.') }
        $G.txtProfileSum.Text = Get-ProfileSummary $it
        $G.cbOutWhere.SelectedIndex = [int]([string]$it.OutDir -ne '')
        $G.dpOutDir.IsEnabled = ([string]$it.OutDir -ne '')
        $G.tbOutDir.Text = [string]$it.OutDir
        $G.tbOutName.Text = [string]$it.OutName
        $G.cbOutExists.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.out_exists.Values, [string]$it.OutExists))
        $G.txtOutPreview.Text = (T 'Will be:') + ' ' + (Get-OutPreview $it)
        Fill-CrfPick $it
        Fill-LazyTab $it
        Update-TabMarks $it
        $G.tbSvtParams.Text = [string]$it.SvtParams
        $G.txtParams.Text = Get-ParamsNote $it
        $G.cbAudio.Items.Clear()
        foreach ($t in $it.AudioTracks) { [void]$G.cbAudio.Items.Add($t.Display) }
        if ($it.AudioIdx -ge 0) { $G.cbAudio.SelectedIndex = $it.AudioIdx }
        $G.cbAudio.IsEnabled = ($sel.Count -eq 1)
        $G.cbAud2Mode.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$AudSeconds, [string]$it.AudSecond))
        $G.cbAudio2.Items.Clear()
        $autoText = (T 'Automatic  [another language, not commentary]')
        $ap = Get-SecondPick $it.AudioTracks ([int]$it.AudioIdx)
        foreach ($t in $it.AudioTracks) { if ([int]$t.Index -eq $ap) { $autoText += ':  ' + $t.Display } }
        if ($ap -lt 0) { $autoText += ':  ' + (T 'none found') }
        [void]$G.cbAudio2.Items.Add($autoText)
        foreach ($t in $it.AudioTracks) { [void]$G.cbAudio2.Items.Add($t.Display) }
        if ([int]$it.AudioIdx2 -ge 0) { $G.cbAudio2.SelectedIndex = [int]$it.AudioIdx2 + 1 } else { $G.cbAudio2.SelectedIndex = 0 }
        $G.cbAudio2.IsEnabled = ($sel.Count -eq 1 -and [string]$it.AudSecond -ne 'off')
        # rc13: a file deleted or added next to the film since it was added shows at once
        if ($sel.Count -eq 1) { try { [void](Update-SideSubs $it) } catch { } }
        Fill-Subs $it -1
        $G.lbSubs.IsEnabled = ($sel.Count -eq 1)
        $G.btnSubToggle.IsEnabled = ($sel.Count -eq 1)
        $G.btnSubAdd.IsEnabled = ($sel.Count -eq 1)
        $G.btnSubConvert.IsEnabled = ($sel.Count -eq 1)
        $G.btnSubUp.IsEnabled = ($sel.Count -eq 1)
        $G.btnSubDown.IsEnabled = ($sel.Count -eq 1)
        $G.cbSubDefault.IsEnabled = ($sel.Count -eq 1)
        $G.cbSubOcr.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.sub_ocr.Values, [string]$it.SubOcr))
        $G.btnSubOcrTest.IsEnabled = ($sel.Count -eq 1)
        $G.btnSubOcrNow.IsEnabled = ($sel.Count -eq 1)
        $G.chkSubOcrLearn.IsChecked = ([string]$it.OcrLearn -eq '1')
        $G.chkSubOcrFixes.IsChecked = ([string]$it.OcrFixes -eq '1')
        $G.chkSubOcrWords.IsChecked = ([string]$it.OcrWords -eq '1')
        $G.chkSubOcrInk.IsChecked = ([string]$it.OcrInk -ne '0')
    }
    finally {
        $G.Loading = $false
        # lines with nothing to say take no room
        foreach ($tb in @($G.txtNote, $G.txtWarn)) { if ([string]$tb.Text -eq '') { $tb.Visibility = 'Collapsed' } else { $tb.Visibility = 'Visible' } }
    }
}

# Characters that would break the batch engine [quotes, percent, exclamation, redirection]
function Test-UnsafeParams([string]$t) { return ($t -match '["%!&|<>^]') }

function Get-ParamsNote($it) {
    if ([string]$it.SvtParams -eq '') { return 'None. Anything typed here comes last, so it overrides the profile.' }
    if (Test-UnsafeParams $it.SvtParams) { return 'Not usable: remove " % ! & | < > ^ from the extra options.' }
    return 'Passed to ' + (Get-EncoderDef $it.Encoder).Name + ' after everything else; checked against its --help when you press Start.'
}

# Options in the extra field that this encoder does not know. One --help per encoder, cached.
function Get-UnknownParams([string]$exe, [string]$params) {
    if ($params.Trim() -eq '' -or $exe -eq '') { return @() }
    if ($null -eq $G.HelpCache) { $G.HelpCache = @{} }
    if (-not $G.HelpCache.ContainsKey($exe)) {
        $r = Invoke-Native $exe @('--help')
        $known = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($m in [regex]::Matches(($r.Out + "`n" + $r.Err), '--[A-Za-z0-9][A-Za-z0-9-]*')) { [void]$known.Add($m.Value.ToLowerInvariant()) }
        $G.HelpCache[$exe] = $known
    }
    $known = $G.HelpCache[$exe]
    if ($known.Count -lt 20) { return @() }   # help text not readable: do not block the encode on a guess
    $bad = @()
    foreach ($m in [regex]::Matches($params, '(?<!\S)--[A-Za-z0-9][A-Za-z0-9-]*')) {
        if (-not $known.Contains($m.Value.ToLowerInvariant())) { $bad += $m.Value }
    }
    return $bad
}

function Edit-Selected([scriptblock]$change) {
    if ($G.Loading) { return }
    foreach ($it in @($G.lvQueue.SelectedItems)) {
        & $change $it
        Normalize-Item $it
    }
    $G.lvQueue.Items.Refresh()
    Show-Details
}

function Esc-Cmd([string]$s) { return $s.Replace('%', '%%') }

function Write-JobFiles($items, [bool]$analyse) {
    $dir = Join-Path $env:TEMP ('av1_job_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $enc = New-Object System.Text.UTF8Encoding($false)
    $j = New-Object System.Collections.Generic.List[string]
    $j.Add('@echo off')
    $j.Add('set "GUI_MODE=1"')
    $j.Add('set "JOB_DIR=' + (Esc-Cmd $dir) + '"')
    $j.Add('set "QN=' + @($items).Count + '"')
    $j.Add('set "CPU_MODE=' + $CpuValues[[math]::Max(0, $G.cbCpu.SelectedIndex)] + '"')
    # The window runs its own countdown for sleep / shut down, with a Cancel button
    $j.Add('set "WHEN_DONE=none"')
    $ap = '0'
    if ($G.chkApprove.IsChecked -and -not $analyse) { $ap = '1' }
    $j.Add('set "APPROVE=' + $ap + '"')
    if ($analyse) { $j.Add('set "ANALYSE_ONLY=1"') } else { $j.Add('set "ANALYSE_ONLY="') }
    for ($i = 0; $i -lt @($items).Count; $i++) {
        $it = @($items)[$i]
        $n = $i + 1
        $j.Add('set "Q_' + $n + '=' + (Esc-Cmd $it.Path) + '"')
        $p = Get-ProfileByName $it.Profile
        $mode = $it.Mode
        $grain = $it.Grain
        if ($analyse) { $mode = 2; $grain = [math]::Max(2, $grain) }
        $f = New-Object System.Collections.Generic.List[string]
        $f.Add('set "S_SRC=' + $it.Workflow + '"')
        $f.Add('set "S_MODE=' + $mode + '"')
        $f.Add('set "S_GRAIN=' + $grain + '"')
        $f.Add('set "S_CRF=' + $it.Crf + '"')
        # 1.1.1: what the window already read from the source, so the engine does not ask ffprobe again
        if ($null -ne $it.Info -and [string]$it.Info.Kind -ne '') {
            $f.Add('set "SI_KIND=' + (Esc-Cmd ([string]$it.Info.Kind)) + '"')
            $f.Add('set "SI_MDCV=' + (Esc-Cmd ([string]$it.Info.Mdcv)) + '"')
            $f.Add('set "SI_CLL=' + (Esc-Cmd ([string]$it.Info.Cll)) + '"')
            $f.Add('set "SI_TEXT=' + (Esc-Cmd ([string]$it.Info.Text)) + '"')
        }
        $subSel = ''
        # rc13: a subtitle file deleted since the film was added is not sent to the encode
        try { [void](Update-SideSubs $it) } catch { }
        if (@($it.SubKeep).Count -gt 0) {
            $f.Add('set "S_SUBS=1"')
            # in the order chosen in the Subtitles tab; output subtitle n = the n-th kept track
            $kept = @($it.SubKeep)
            # rc11: a text file next to the film is "-map F:n", its details in SUB_FILES [n*lang*title*forced*path]
            $files = @(); $noOcr = @()
            $maps = @()
            foreach ($k in $kept) {
                $t = $null
                foreach ($x in $it.SubTracks) { if ([int]$x.Index -eq [int]$k) { $t = $x } }
                if ($null -ne $t -and [bool]$t.Ext) {
                    $maps += ('-map F:' + $files.Count)
                    $files += (([string]$files.Count) + '*' + [string]$t.Lang + '*' + [string]$t.Title + '*' + @('0', '1')[[int][bool]$t.Forced] + '*' + [string]$t.File)
                }
                else {
                    $maps += ('-map 2:s:' + $k)
                    if ($null -ne $t -and $null -ne (Find-SideSubFor @($it.SubTracks) $t)) { $noOcr += [string]$k }
                }
            }
            $f.Add('set "SUB_FILES=' + (Esc-Cmd ($files -join '|')) + '"')
            $f.Add('set "SUB_NOOCR=' + ($noOcr -join ',') + '"')
            $subSel = ($maps -join ' ') + ' -map 2:t?'
            if ([int]$it.SubDefault -ge -1) {
                for ($sn = 0; $sn -lt $kept.Count; $sn++) {
                    if ([int]$kept[$sn] -eq [int]$it.SubDefault) { $subSel += (' -disposition:s:' + $sn + ' +default') }
                    else { $subSel += (' -disposition:s:' + $sn + ' -default') }
                }
            }
        }
        else { $f.Add('set "S_SUBS=0"') }
        $f.Add('set "SUB_SEL=' + $subSel + '"')
        $f.Add('set "AUD_FIXED=1"')
        $f.Add('set "AUD_IDX=' + $it.AudioIdx + '"')
        $lang = 'und'
        foreach ($t in $it.AudioTracks) { if ($t.Index -eq $it.AudioIdx) { $lang = $t.Lang } }
        $f.Add('set "AUD_LANG=' + (Esc-Cmd $lang) + '"')
        $i2 = Get-Audio2Idx $it
        $lang2 = 'und'
        foreach ($t in $it.AudioTracks) { if ([int]$t.Index -eq $i2) { $lang2 = $t.Lang } }
        $f.Add('set "AUD2_IDX=' + $i2 + '"')
        $f.Add('set "AUD2_LANG=' + (Esc-Cmd $lang2) + '"')
        # rc9: keys the engine reads; the window turns crf, mode, grain and subs into S_ values above
        foreach ($k in $ProfileDefaults.Keys) {
            if (@('description', 'crf', 'crf_tv', 'mode', 'grain', 'subs', 'encoder', 'preset_4k') -contains $k) { continue }
            $v = [string]$p[$k]
            if ($k -eq 'denoiser') { $v = $it.Denoiser }
            $f.Add('set "PF_' + $k + '=' + (Esc-Cmd $v) + '"')
        }
        # v1: per-file choices made in the window override the profile
        $f.Add('set "PF_crop=' + $it.Crop + '"')
        $f.Add('set "PF_preset=' + (Esc-Cmd $it.Preset) + '"')
        $f.Add('set "PF_keyint=' + (Esc-Cmd $it.Keyint) + '"')
        $f.Add('set "PF_svt_params=' + (Esc-Cmd $it.SvtParams) + '"')
        $f.Add('set "PF_resize=' + $it.Resize + '"')
        $f.Add('set "PF_tune=' + $it.Tune + '"')
        $f.Add('set "PF_vboost=' + $it.VBoost + '"')
        $f.Add('set "PF_film_grain=' + $it.FilmGrain + '"')
        $f.Add('set "PF_grain_iso=' + $it.GrainIso + '"')
        $f.Add('set "PF_grain_strength=' + $it.GrainStr + '"')
        # 1.2.0: the list settings from the one table [$ItemChoices]
        foreach ($ic in $ItemChoices) { $f.Add('set "PF_' + $ic.Key + '=' + [string]$it.($ic.Prop) + '"') }
        $f.Add('set "OCR_AI=' + (Get-OcrAiFlag) + '"')
        $f.Add('set "OCR_TESS=' + (Get-OcrTessFlag) + '"')
        $f.Add('set "OCR_HEAVY=' + (Get-OcrHeavyFlag) + '"')
        # 1.1: auto = measure the film's grain; fixed = the film-relative plan. The strength always travels.
        if ($it.KnlmAuto -eq '1') { $f.Add('set "PF_knlm_h=auto"') } else { $f.Add('set "PF_knlm_h=fixed"') }
        $f.Add('set "PF_knlm_scale=' + ([double]$it.KnlmScale).ToString('0.0##', $inv) + '"')
        $dt = Get-DarkTuneValues $it $p
        $f.Add('set "PF_luma_bias=' + $dt[0] + '"')
        $f.Add('set "PF_enable_qm=' + $dt[1] + '"')
        $f.Add('set "PF_qm_min=' + $dt[2] + '"')
        $f.Add('set "PF_audio_format=' + $it.AudFormat + '"')
        $f.Add('set "PF_audio_channels=' + $it.AudChannels + '"')
        $f.Add('set "PF_audio_kbps=' + $it.AudKbps + '"')
        $f.Add('set "PF_audio_norm=' + $it.AudNorm + '"')
        $f.Add('set "PF_audio_loudness=' + $it.AudLoud + '"')
        $f.Add('set "PF_audio_dialogue=' + $it.AudDialog + '"')
        $f.Add('set "PF_audio_second=' + $it.AudSecond + '"')
        $f.Add('set "PF_out_dir=' + (Esc-Cmd ([string]$it.OutDir).TrimEnd('\')) + '"')
        $f.Add('set "PF_out_name=' + (Esc-Cmd $it.OutName) + '"')
        $f.Add('set "PF_out_exists=' + $it.OutExists + '"')
        $f.Add('set "S_SVT_EXE=' + (Esc-Cmd (Get-EncoderExe $it.Encoder)) + '"')
        $f.Add('set "S_ENC_NAME=' + (Get-EncoderDef $it.Encoder).Name + '"')
        # $i + 1, not $n: the file number must always match Q_<number> in job.cmd
        [System.IO.File]::WriteAllLines((Join-Path $dir ('item_' + ($i + 1) + '.cmd')), $f.ToArray(), $enc)
    }
    [System.IO.File]::WriteAllLines((Join-Path $dir 'job.cmd'), $j.ToArray(), $enc)
    return $dir
}

# The thin progress line on the Files page, and the page names
function Update-Strip {
    if ($G.Running) {
        $G.bdStrip.Visibility = 'Visible'
        $line = [string]$G.txtNow.Text
        if ([string]$G.stEta.Text -ne '' -and [string]$G.stEta.Text -ne '-') { $line += '   |   ' + $G.stEta.Text + ' left' }
        $G.txtStrip.Text = $line
        $G.txtStripPct.Text = [string]$G.txtPct.Text
        $G.pbStrip.Value = $G.pb.Value
        $G.hdrEncoding.Text = (T 'ENCODING') + '  ' + [string]$G.txtPct.Text
    }
    else {
        $G.bdStrip.Visibility = 'Collapsed'
        $G.hdrEncoding.Text = (T 'ENCODING')
    }
    $G.hdrFiles.Text = ((T 'FILES') + '  ({0})' -f $G.Queue.Count)
}

function Set-Running([bool]$on) {
    $G.Running = $on
    if ($on) { Show-Page 'encoding' }
    $G.btnStart.IsEnabled = -not $on
    $G.btnStop.IsEnabled = $on -and -not $G.Analyse
    $G.btnAbort.IsEnabled = $on
    $G.btnPause.IsEnabled = $on
    if (-not $on) { $G.PausedPids = @(); $G.btnPause.Content = (T 'Pause') }
    $G.spQueueTools.IsEnabled = -not $on
    $G.spPlanTools.IsEnabled = -not $on
    $G.wpGlobal.IsEnabled = -not $on
    $G.btnSettings.IsEnabled = -not $on
    $G.btnSetup.IsEnabled = -not $on
    Set-DetailsEnabled ((-not $on) -and (@($G.lvQueue.SelectedItems).Count -gt 0))
    $G.bdAppSettings.IsEnabled = -not $on
    if (-not $on) {
        $G.btnApprove.IsEnabled = $false
        $G.btnHold.IsEnabled = $false
        $G.btnSkip.IsEnabled = $false
        $G.pb.IsIndeterminate = $false
    }
}

function Get-PlanDir($it) {
    $dir = [System.IO.Path]::GetDirectoryName($it.Path)
    $base = [System.IO.Path]::GetFileNameWithoutExtension($it.Path)
    $d = Join-Path $dir ($base + '_plan')
    if (-not (Test-Path -LiteralPath (Join-Path $d 'plan.csv'))) {
        $old = Join-Path $dir ($base + '_v4.2_plan')
        if (Test-Path -LiteralPath (Join-Path $old 'plan.csv')) { return $old }
    }
    return $d
}

function Get-PlanText($it) {
    $pd = Get-PlanDir $it
    $pc = Join-Path $pd 'plan.csv'
    $t = ''
    if (Test-Path -LiteralPath $pc) {
        $n = [math]::Max(0, @([System.IO.File]::ReadAllLines($pc) | Where-Object { $_.Trim() -ne '' }).Count - 1)
        $t = ((T 'Grain plan: {0} scenes') -f $n)
        if (Test-Path -LiteralPath (Join-Path $pd 'plan_original.csv')) { $t += ', ' + (T 'edited by hand') }
        if ($it.Mode -ne 2) { $t += '  ' + (T '[used in adaptive mode only]') }
        $t += '.'
    }
    elseif ($it.Mode -eq 2) { $t = (T 'No grain plan yet. It is made when the encode starts, or press Analyse plan to make it now and edit it first.') }
    $cal = Join-Path $pd 'knlm_calibration.txt'
    if (Test-Path -LiteralPath $cal) {
        $kv = Read-KeyValueFile $cal
        if ($kv['info']) { $t += '  ' + (T 'The grain of this film is measured.') }
    }
    return $t.Trim()
}

function Start-Engine($items, [bool]$analyse) {
    $items = @($items)
    if ($items.Count -eq 0) { Gui-Msg 'Add at least one film first.'; return }
    $problems = @()
    foreach ($it in $items) {
        $d = Get-EncoderDef $it.Encoder
        $exe = Get-EncoderExe $d.Id
        if ($exe -eq '') { $problems += ($it.Name + ': ' + $d.Name + ' is not installed [Setup and updates > Build latest].'); continue }
        if (Test-UnsafeParams $it.SvtParams) { $problems += ($it.Name + ': the extra options contain " % ! & | < > or ^.'); continue }
        $bad = @(Get-UnknownParams $exe $it.SvtParams)
        if ($bad.Count -gt 0) { $problems += ($it.Name + ': ' + $d.Name + ' does not know ' + ($bad -join ', ') + '.') }
    }
    if ($problems.Count -gt 0) { Gui-Msg ("Nothing was started:`n`n" + ($problems -join "`n")); return }
    if (-not $analyse) {
        $space = Test-QueueSpace $items
        if ($space -ne '') {
            if ((Show-Ask 'Low disk space' ($space + "`n`nThe encode stops with an error if the drive fills up.") @('Start anyway', 'Cancel')) -ne 'Start anyway') { return }
        }
    }
    $G.RunSaved = 0.0
    $G.btnOpenOut.Visibility = 'Collapsed'
    $G.btnPlayOut.Visibility = 'Collapsed'
    $G.Analyse = $analyse
    $G.JobItems = $items
    $G.JobDir = Write-JobFiles $items $analyse
    foreach ($it in $items) { if ($analyse) { $it.Status = 'Queued [plan]' } else { $it.Status = 'Queued'; $it.Quality = '' } }
    $G.lvQueue.Items.Refresh()
    $G.LastStage = ''
    $G.ApproveSince = $null
    $G.Held = $false
    $G.Aborted = $false
    $G.ExitSeen = $null
    $G.DoneAt = $null
    $G.dpDone.Visibility = 'Collapsed'
    Reset-Stats
    # 1.2.0: the engine is PowerShell [av1_helper.ps1 -Mode engine]; master_encode.bat only forwards to it
    $jobFile = Join-Path $G.JobDir 'job.cmd'
    $psExe = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }
    $argLine = (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $AppRoot 'av1_helper.ps1'), '-Mode', 'engine', '-Job', $jobFile) | ForEach-Object { Quote-Arg $_ }) -join ' '
    $G.Proc = $null
    $G.Engine = $null
    $what = 'Encoding'
    if ($analyse) { $what = 'Plan analysis' }
    Append-Log ("`r`n==== " + $what + ' started ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ', ' + $items.Count + " file(s) ====`r`n")
    $useConsole = ([string]$G.Cfg['GUI_CONSOLE'] -eq '1')
    if (-not $useConsole) {
        try {
            Ensure-Proc
            $logDir = Join-Path $G.Here 'logs'
            New-Item -ItemType Directory -Force -Path $logDir | Out-Null
            $G.EngineLog = Join-Path $logDir ('engine_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
            $G.Proc = [Av1Proc]::Start($psExe, $argLine, $G.EngineLog)
        }
        catch {
            # the output panel could not start: the engine still runs, in its own console window
            Write-LogFile 'errors.log' ('output capture: ' + $_.Exception.ToString())
            Append-Log ('Could not show the engine output here [' + $_.Exception.Message + "]. Using a console window instead.`r`n")
            $G.Proc = $null
            $useConsole = $true
        }
    }
    if ($useConsole) {
        $G.Engine = Start-Process -FilePath $psExe -ArgumentList $argLine -PassThru
        Append-Log "The engine runs in its own console window [Settings > Extras].`r`n"
    }
    Set-Running $true
    $G.txtNow.Text = (T 'Starting the engine...')
    $G.txtStage.Text = ''
    $G.Tick = 0
    $G.Timer.Start()
}

function Send-Answer([string]$a) {
    if ($null -eq $G.JobDir -or $G.CurIndex -lt 1) { return }
    [System.IO.File]::WriteAllText((Join-Path $G.JobDir ('answer_' + $G.CurIndex + '.txt')), $a)
    if ($a -eq 'H') { $G.Held = $true; $G.btnHold.IsEnabled = $false }
    else { $G.btnApprove.IsEnabled = $false; $G.btnHold.IsEnabled = $false; $G.btnSkip.IsEnabled = $false }
}

# ---- engine output panel ----
function Append-Log([string]$t) {
    if ($t -eq '') { return }
    $G.tbLog.AppendText($t)
    $G.LogChars += $t.Length
    if ($G.LogChars -gt 700000) {
        $all = $G.tbLog.Text
        $G.tbLog.Text = '[older output trimmed - the full log is in the logs folder]' + "`r`n" + $all.Substring($all.Length - 400000)
        $G.LogChars = $G.tbLog.Text.Length
    }
    if ($G.chkFollow.IsChecked) { $G.tbLog.ScrollToEnd() }
}

# 1.2.0: the live line has room for several things at once. Each progress line goes to its own slot by its
# label [the text before the first ": "], so the subtitle reading in the background no longer overwrites the
# scene scan or the encode: the main stage on the left, background work [subtitle tracks, audio] to its right.
# A slot goes when its task writes its last line, says done, or has been quiet for a minute.
function Get-LiveLabel([string]$t) {
    $m = [regex]::Match($t.Trim(), '^(.{2,60}?):\s')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return ''
}
function Test-LiveBackground([string]$label) { return ($label -match '^(Track \d+|Audio)') }
function Set-LiveSlot([string]$text) {
    if ($null -eq $G.LiveSlots) { $G.LiveSlots = [ordered]@{} }
    $t = $text.Trim()
    if ($t -eq '') { return }
    $label = Get-LiveLabel $t
    if ($label -eq '') { $label = '(main)' }
    $G.LiveSlots[$label] = @{ Text = $t; At = [DateTime]::Now }
}
function Clear-LiveSlots([bool]$all) {
    if ($null -eq $G.LiveSlots) { $G.LiveSlots = [ordered]@{} }
    foreach ($k in @($G.LiveSlots.Keys)) { if ($all -or -not (Test-LiveBackground $k)) { $G.LiveSlots.Remove($k) } }
    Show-LiveSlots
}
function Show-LiveSlots {
    if ($null -eq $G.LiveSlots) { $G.LiveSlots = [ordered]@{} }
    $now = [DateTime]::Now
    foreach ($k in @($G.LiveSlots.Keys)) {
        $sl = $G.LiveSlots[$k]
        $age = ($now - $sl.At).TotalSeconds
        # 1.2.0: background work [subtitle tracks, audio] keeps its slot until its last line, "done" or the end
        # of the run: it can go quiet for minutes while it works [it was dropped after 60 s, so the scene scan
        # looked as if it had replaced it]
        $limit = 60; if (Test-LiveBackground $k) { $limit = 1800 }
        if ($age -gt $limit -or ($age -gt 3 -and ($sl.Text -match 'done\.?$' -or [bool]$sl.Done))) { $G.LiveSlots.Remove($k) }
    }
    # the main stage first, background work after it, each in the order it started
    $keys = @(@($G.LiveSlots.Keys | Where-Object { -not (Test-LiveBackground $_) }) + @($G.LiveSlots.Keys | Where-Object { Test-LiveBackground $_ }))
    $boxes = @($G.txtLive, $G.txtLive2, $G.txtLive3)
    $n = [math]::Max(1, [math]::Min(3, $keys.Count))
    for ($i = 0; $i -lt 3; $i++) {
        $txt = ''; if ($i -lt $keys.Count) { $txt = [string]$G.LiveSlots[$keys[$i]].Text }
        if ($i -eq 0 -and $txt -eq '') { $txt = ' ' }
        $boxes[$i].Text = $txt
        if ($i -lt $n) { $G.gridLive.ColumnDefinitions[$i].Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star) }
        else { $G.gridLive.ColumnDefinitions[$i].Width = New-Object System.Windows.GridLength(0) }
    }
}

# 1.2.0: the audio encode in the background, read from its ffmpeg progress files: "Audio: loudness 40%"
# [the first of the two passes], "Audio: encoding 63%"; "Audio 2" for the second track. Its slot goes when
# its status file is written.
function Update-AudioSlots([string]$files) {
    if ($files -eq '' -or $G.StDur -le 0) { return }
    if ($null -eq $G.LiveSlots) { $G.LiveSlots = [ordered]@{} }
    foreach ($e in $files.Split('|')) {
        $f = $e.Split('*')
        if ($f.Count -lt 3) { continue }
        $label = 'Audio'
        if ($f[0] -match '_audio2\.progress$') { $label = 'Audio 2' }
        if (Test-Path -LiteralPath $f[2]) {
            if ($G.LiveSlots.Contains($label) -and -not [bool]$G.LiveSlots[$label].Done) { Set-LiveSlot ($label + ': ' + (T 'done.')); $G.LiveSlots[$label].Done = $true }
            continue
        }
        $what = ''; $pf = ''
        if (Test-Path -LiteralPath $f[0]) { $what = (T 'encoding'); $pf = $f[0] }
        elseif (Test-Path -LiteralPath ($f[1] + '.loud.txt.p')) { $what = (T 'loudness'); $pf = $f[1] + '.loud.txt.p' }
        if ($pf -eq '') { if (-not $G.LiveSlots.Contains($label)) { Set-LiveSlot ($label + ': ' + (T 'starting...')) }; continue }
        $ms = [regex]::Matches((Read-Tail $pf), 'out_time_us=(\d+)')
        $pct = 0.0
        if ($ms.Count -gt 0) { $pct = [math]::Min(100.0, 100.0 * ([double]$ms[$ms.Count - 1].Groups[1].Value / 1000000.0) / $G.StDur) }
        Set-LiveSlot ('{0}: {1} {2}%' -f $label, $what, [math]::Floor($pct))
    }
}

function Drain-Output {
    if ($null -eq $G.Proc) { return }
    $sb = New-Object System.Text.StringBuilder
    $item = ''
    $k = 0
    while ($k -lt 5000 -and $G.Proc.Q.TryDequeue([ref]$item)) {
        $k++
        if ($item.Length -lt 1) { continue }
        $text = $item.Substring(1)
        if ($item[0] -eq 'L') {
            [void]$sb.Append($text).Append("`r`n")
            # a task's last line [its summary] ends its slot ["Track 1: 1008 subtitles, 0 empty"]
            $ll = Get-LiveLabel $text
            if ($ll -ne '' -and $null -ne $G.LiveSlots -and $G.LiveSlots.Contains($ll)) { $G.LiveSlots.Remove($ll) }
        }
        else { Set-LiveSlot $text }
        if ($text.IndexOf('Encoding:') -ge 0) { Read-SvtProgress $text }
    }
    if ($sb.Length -gt 0) { Append-Log $sb.ToString() }
    Show-LiveSlots
}

# ---- live encode statistics [FastFlix style] ----
$SvtRx = New-Object System.Text.RegularExpressions.Regex('Encoding:\s*(\d+)(?:\s*/\s*\d+)?\s*Frames\s*@\s*([\d.]+)\s*fps\s*\|\s*([\d.]+)\s*kb/s\s*\|\s*Size:\s*([\d.]+)\s*(KB|MB|GB|B)?(?:.*?Time:\s*(\d+):(\d+):(\d+))?')

function Reset-Stats {
    $G.Enc = $null
    $G.EncSamples = New-Object System.Collections.Generic.List[object]
    foreach ($n in @('stSize', 'stEta', 'stSpeed', 'stRate', 'stFrames')) { $G[$n].Text = '-' }
    foreach ($n in @('stSizeSub', 'stEtaSub', 'stSpeedSub', 'stRateSub', 'stFramesSub')) { $G[$n].Text = '' }
    $G.txtPct.Text = ''
}

function Read-SvtProgress([string]$t) {
    $t = $t -replace '\x1b\[[0-9;?]*[@-~]', ''
    $m = $SvtRx.Match($t)
    if (-not $m.Success) { return }
    $frames = [double]::Parse($m.Groups[1].Value, $inv)
    $mb = [double]::Parse($m.Groups[4].Value, $inv)
    switch ($m.Groups[5].Value) { 'KB' { $mb = $mb / 1024.0 } 'GB' { $mb = $mb * 1024.0 } 'B' { $mb = $mb / 1048576.0 } }
    $el = -1.0
    if ($m.Groups[6].Success) { $el = [double]$m.Groups[6].Value * 3600 + [double]$m.Groups[7].Value * 60 + [double]$m.Groups[8].Value }
    if ($null -ne $G.Enc -and $frames -lt $G.Enc.Frames) { $G.EncSamples.Clear() }   # a new encode started
    $now = Get-Date
    $G.Enc = New-Object PSObject -Property @{ Frames = $frames; Fps = [double]::Parse($m.Groups[2].Value, $inv); Kbps = [double]::Parse($m.Groups[3].Value, $inv); MB = $mb; Elapsed = $el; At = $now }
    $G.EncSamples.Add(@($now, $frames, $mb))
    while ($G.EncSamples.Count -gt 2 -and ($now - $G.EncSamples[0][0]).TotalSeconds -gt 180) { $G.EncSamples.RemoveAt(0) }
    $G.StatsDirty = $true
}

# Rate over the last $sec seconds of samples: @(frames per second, MB per second) or $null
function Get-WindowRate([double]$sec) {
    $n = $G.EncSamples.Count
    if ($n -lt 2) { return $null }
    $last = $G.EncSamples[$n - 1]
    $first = $null
    for ($i = $n - 2; $i -ge 0; $i--) {
        $first = $G.EncSamples[$i]
        if (($last[0] - $first[0]).TotalSeconds -ge $sec) { break }
    }
    $dt = ($last[0] - $first[0]).TotalSeconds
    if ($dt -lt 2 -or $last[1] -le $first[1]) { return $null }
    return @((($last[1] - $first[1]) / $dt), (($last[2] - $first[2]) / $dt), (($last[1] - $first[1])))
}

function Format-Dur([double]$sec) {
    if ($sec -lt 0 -or [double]::IsInfinity($sec) -or [double]::IsNaN($sec)) { return '-' }
    $ts = [timespan]::FromSeconds([math]::Round($sec))
    return ('{0}:{1:00}:{2:00}' -f [math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds)
}

function Update-Stats {
    $e = $G.Enc
    if ($null -eq $e) { return }
    $G.StatsDirty = $false
    $dur = $G.StDur
    $fpsSrc = $G.StFps
    if ($fpsSrc -le 0) { $fpsSrc = 23.976 }
    $total = $dur * $fpsSrc
    $frac = 0.0
    if ($total -gt 0) { $frac = [math]::Min(0.9999, $e.Frames / $total) }
    $G.pb.IsIndeterminate = $false
    $G.pb.Value = 100.0 * $frac
    $G.txtPct.Text = (100.0 * $frac).ToString('0.0', $inv) + ' %'

    # size: what is written so far, scaled up to the whole film, plus the audio
    $audMB = $G.StAudio * 1000.0 / 8.0 * $dur / 1048576.0
    # rc7: with chunks the engine's estimate [each chunk to do counted like the nearest finished one] is
    # better than scaling up what is written, because the samples are spread over the film
    $chunkEst = ([string]$G.StEstFrom -ne '' -and $G.StEstimate -ne '' -and $G.StEstimate -ne 'N/A')
    if ($chunkEst) { $G.stSize.Text = $G.StEstimate + ' GB' }
    elseif ($frac -ge 0.003) {
        $finalGB = (($e.MB / $frac) * 1.003 + $audMB) / 1024.0
        $G.stSize.Text = $finalGB.ToString('0.00', $inv) + ' GB'
    }
    else { $G.stSize.Text = '...' }
    $sub = 'written ' + ($e.MB / 1024.0).ToString('0.00', $inv) + ' GB'
    if ($chunkEst -and [string]$G.StEstFrom -match '^(\d+) of (\d+) chunks') { $sub += '  |  ' + ((T 'from {0} of {1} finished chunks') -f $Matches[1], $Matches[2]) }
    elseif ($G.StEstimate -ne '' -and $G.StEstimate -ne 'N/A') { $sub += '  |  ' + (T 'probes said') + ' ' + $G.StEstimate + ' GB' }
    $G.stSizeSub.Text = $sub

    # speed: SVT-AV1 reports the average; the current speed comes from the last 20 seconds
    $avg = $e.Fps
    $w20 = Get-WindowRate 20
    $w90 = Get-WindowRate 90
    $G.stSpeed.Text = $avg.ToString('0.0', $inv) + ' fps'
    $s2 = ''
    if ($null -ne $w20) { $s2 = 'now ' + ([double]$w20[0]).ToString('0.0', $inv) + ' fps  |  ' }
    $G.stSpeedSub.Text = $s2 + ($avg / $fpsSrc).ToString('0.00', $inv) + 'x realtime'
    if ([string]$G.LoadText -ne '') { $G.stSpeedSub.Text += '  |  ' + $G.LoadText }

    # time left: the last 90 seconds count most once there are enough of them
    $rate = $avg
    if ($null -ne $w90 -and [double]$w90[0] -gt 0) { $rate = 0.5 * $avg + 0.5 * [double]$w90[0] }
    if ($rate -gt 0 -and $total -gt 0) {
        $left = ($total - $e.Frames) / $rate
        $G.stEta.Text = Format-Dur $left
        $fin = (Get-Date).AddSeconds($left)
        $day = ''
        if ($fin.Date -gt (Get-Date).Date) { $day = $fin.ToString('ddd ', [System.Globalization.CultureInfo]::CurrentCulture) }
        $G.stEtaSub.Text = 'finishes ' + $day + $fin.ToString('HH:mm')
    }

    $G.stRate.Text = ([math]::Round($e.Kbps)).ToString('N0', $inv) + ' kb/s'
    if ($null -ne $w20 -and [double]$w20[0] -gt 0) {
        $kbNow = [double]$w20[1] * 1048576.0 * 8.0 / 1000.0 / ([double]$w20[0] / $fpsSrc)
        $G.stRateSub.Text = 'now ' + ([math]::Round($kbNow)).ToString('N0', $inv) + ' kb/s'
    }
    $G.stFrames.Text = ([math]::Round($e.Frames)).ToString('N0', $inv)
    $fs = ''
    if ($total -gt 0) { $fs = 'of ' + ([math]::Round($total)).ToString('N0', $inv) }
    if ($e.Elapsed -ge 0) { $fs += '  |  elapsed ' + (Format-Dur $e.Elapsed) }
    $G.stFramesSub.Text = $fs
}

function Poll-Status {
    $st = Read-KeyValueFile (Join-Path $G.JobDir 'status.txt')
    $items = @($G.JobItems)
    $res = @()
    $rf = Join-Path $G.JobDir 'results.txt'
    if (Test-Path -LiteralPath $rf) { $res = @([System.IO.File]::ReadAllLines($rf) | Where-Object { $_.Trim() -ne '' }) }
    for ($k = 0; $k -lt $res.Count -and $k -lt $items.Count; $k++) {
        $f = $res[$k].Split('|')
        if ($f[0] -eq 'OK') {
            $x = $items[$k]
            $outGB = To-Num (([string]$f[2]) -replace '[^0-9.]', '')
            $txt = 'Done  ' + $f[2]
            if ([double]$x.SrcGB -gt 0 -and $outGB -gt 0) { $txt += ('  -' + [math]::Round(100.0 * (1.0 - $outGB / [double]$x.SrcGB)) + '%') }
            $x.Status = $txt
            if ($f.Count -ge 5 -and $f[4].Trim() -ne '') { $x.Quality = $f[4].Trim() }
            if ($f.Count -ge 6 -and $f[5].Trim() -ne '') { $x.OutPath = $f[5].Trim(); $G.LastOut = $x.OutPath }
            if (-not $x.Logged) {
                $x.Logged = $true
                $vfps = ''
                if ($f.Count -ge 7) { $vfps = ([string]$f[6]).Trim() }
                Add-History $x $outGB ([string]$f[3]) ([string]$x.Quality) ([string]$x.OutPath) $vfps
                $G.RunSaved += ([double]$x.SrcGB - $outGB)
            }
        }
        elseif ($f[0] -eq 'PLAN') { $items[$k].Status = 'Plan ready' }
        elseif ($f[0] -eq 'FAIL') { $items[$k].Status = 'Failed' }
        elseif ($f.Count -ge 3 -and ([string]$f[2]).StartsWith('already exists')) { $items[$k].Status = 'Skipped: output exists' }
        else { $items[$k].Status = 'Skipped' }
    }
    $idx = 0
    if ($st.Contains('index')) { $idx = [int](To-Num $st['index']) }
    $G.CurIndex = $idx
    $stage = [string]$st['stage']
    $detail = [string]$st['detail']
    $G.StDur = To-Num $st['duration']
    try { Update-AudioSlots ([string]$st['audio_files']) } catch { }
    $G.StFps = To-Num $st['fps']
    $G.StAudio = To-Num $st['audio_kbps']
    $G.StEstimate = [string]$st['estimate']
    $G.StEstFrom = [string]$st['estimate_from']
    # 1.1 load meter [written by the engine's watcher every 3 s]
    $G.LoadText = ''
    $lf = Join-Path $G.JobDir 'load.txt'
    if ((Test-Path -LiteralPath $lf) -and ((Get-Date) - (Get-Item -LiteralPath $lf).LastWriteTime).TotalSeconds -lt 12) {
        # rc3: read without locking; the watcher rewrites this file every 3 s and a locked read filled errors.log
        $ld = @{}
        try {
            $fs = New-Object System.IO.FileStream($lf, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
            try { $rd = New-Object System.IO.StreamReader($fs); $txt = $rd.ReadToEnd() } finally { $fs.Close() }
            foreach ($ln in ($txt -split "`r?`n")) { $q = $ln.IndexOf('='); if ($q -gt 0) { $ld[$ln.Substring(0, $q).Trim()] = $ln.Substring($q + 1).Trim() } }
        }
        catch { $ld = @{} }
        $lc = [int](To-Num $ld['cpu']); $lg = [int](To-Num $ld['gpu'])
        $parts = @()
        if ([string]$ld['cpu'] -ne '' -and $lc -ge 0) { $parts += ('CPU ' + $lc + '%') }
        if ([string]$ld['gpu'] -ne '' -and $lg -ge 0) { $parts += ('GPU ' + $lg + '%') }
        if ($parts.Count -gt 0) { $G.LoadText = ($parts -join '  ') }
    }
    if ($idx -ge 1 -and $idx -le $items.Count -and $res.Count -lt $idx) {
        $names = @{ analysing = 'Analysing'; adaptive = 'Grain plan'; calibrating = 'Measuring grain'; indexing = 'Indexing'; scenecrf = 'Per-scene CRF'; probes = 'Probes'; quality = 'Scoring'; approve = 'Waiting for you'; encoding = 'Encoding'; audio = 'Audio'; muxing = 'Muxing' }
        $s = $names[$stage]
        if ($null -eq $s) { $s = 'Working' }
        if ($stage -eq 'encoding' -and $G.txtPct.Text -ne '') { $s = 'Encoding ' + $G.txtPct.Text }
        $items[$idx - 1].Status = $s
        if ([string]$st['quality'] -ne '') { $items[$idx - 1].Quality = [string]$st['quality'] }
    }
    $G.lvQueue.Items.Refresh()
    if ($idx -ge 1) {
        $G.txtNow.Text = ((T 'File {0} of {1}:  {2}') -f $idx, $st['total'], $st['name'])
        # 1.1: the source size after the name
        $ji = @($G.JobItems)
        if ($idx -le $ji.Count -and [double]$ji[$idx - 1].SrcGB -gt 0) { $G.txtNow.Text += '  -  ' + ((T '{0} source') -f (Format-Size ([double]$ji[$idx - 1].SrcGB))) }
    }
    if ((Get-PausedCount) -gt 0) { $G.txtNow.Text = (T 'PAUSED') + '  -  ' + $G.txtNow.Text }

    $stageText = @{
        analysing   = (T 'Reading the file and scanning for black bars.')
        adaptive    = (T 'Grain plan: scene cuts and grain in one pass over the film.')
        calibrating = (T 'Measuring the film''s grain and what the grain tables put back [once per film, then cached].')
        indexing    = (T 'Indexing the source for VapourSynth [first time only].')
        scenecrf    = (T 'Per-scene CRF: a short sample of every chunk is encoded and scored to choose its CRF.')
        probes      = ((T 'Encoding probe {0} for the preview reel and the estimate.') -f $detail)
        quality     = (T 'Scoring the probes against the source.')
        approve     = (T 'Preview ready.')
        encoding    = (T 'Encoding the film.')
        audio       = (T 'Video done, waiting for the audio.')
        muxing      = (T 'Muxing the final file.')
        finished    = (T 'Queue finished.')
    }
    $t = $stageText[$stage]
    if ($null -ne $t) { $G.txtStage.Text = $t }

    if ($stage -ne $G.LastStage) {
        $G.LastStage = $stage
        if ($stage -eq 'approve') { $G.ApproveSince = Get-Date; $G.Held = $false; $G.btnApprove.IsEnabled = $true; $G.btnHold.IsEnabled = $true; $G.btnSkip.IsEnabled = $true }
        else { $G.btnApprove.IsEnabled = $false; $G.btnHold.IsEnabled = $false; $G.btnSkip.IsEnabled = $false }
        if ($stage -eq 'analysing') { Reset-Stats }
        # [the background work keeps its slot across stages]
        if ($stage -ne 'encoding') { Clear-LiveSlots $false }
        $G.LastApprove = ''
    }
    # rc7: with chunks the question comes while the encode goes on [approve = wait or held in the status]
    $ap = [string]$st['approve']
    if ($stage -eq 'encoding') {
        if ($ap -ne [string]$G.LastApprove) {
            $G.LastApprove = $ap
            if ($ap -eq 'wait') { $G.ApproveSince = Get-Date; $G.Held = $false; $G.btnApprove.IsEnabled = $true; $G.btnHold.IsEnabled = $true; $G.btnSkip.IsEnabled = $true }
            elseif ($ap -eq 'held') { $G.Held = $true; $G.btnApprove.IsEnabled = $true; $G.btnHold.IsEnabled = $false; $G.btnSkip.IsEnabled = $true }
            else { $G.btnApprove.IsEnabled = $false; $G.btnHold.IsEnabled = $false; $G.btnSkip.IsEnabled = $false }
        }
        if ($ap -eq 'wait' -and $null -ne $G.ApproveSince) {
            $left = [int]([int](To-Num $G.Cfg['AUTO_WAIT']) - ((Get-Date) - $G.ApproveSince).TotalSeconds)
            $G.txtStage.Text = ((T 'Preview ready while the encode goes on. Skip file stops it, Wait holds the chunks not started yet. This closes by itself in {0} s.') -f [math]::Max(0, $left))
        }
        elseif ($ap -eq 'held') { $G.txtStage.Text = (T 'Holding: the chunks already running finish and no new ones start. Press Encode to go on, or Skip file.') }
    }
    if ($stage -eq 'approve' -and $null -ne $G.ApproveSince) {
        if ($G.Held) { $G.txtStage.Text = (T 'Preview ready. Waiting for you: press Encode or Skip file.') }
        else {
            $left = [int]([int](To-Num $G.Cfg['AUTO_WAIT']) - ((Get-Date) - $G.ApproveSince).TotalSeconds)
            $G.txtStage.Text = ((T 'Preview ready. Encoding starts by itself in {0} s unless you press Wait or Skip.') -f [math]::Max(0, $left))
        }
    }

    $est = ''
    if ($st['estimate'] -and $st['estimate'] -ne 'N/A') {
        $ef = [string]$st['estimate_from']
        if ($ef -ne '') { $est = (T 'Estimate:') + ' ~' + $st['estimate'] + ' GB' } else { $est = (T 'Probe estimate:') + ' ~' + $st['estimate'] + ' GB' }
        if ([string]$st['estimate_pct'] -match '^-?\d+$') { $est += ', ' + ((T '{0}% smaller') -f $st['estimate_pct']) }
        if ($ef -match '^(\d+) of (\d+) chunks') { $est += '  ' + ((T '[from {0} of {1} finished chunks]') -f $Matches[1], $Matches[2]) }
    }
    if ($st['eta'] -and $st['eta'] -ne 'N/A') { $est += '   |   ~' + $st['eta'] }
    $G.txtEstimate.Text = $est
    $q = [string]$st['quality']
    if ($q -ne '') {
        if ([string]$st['estimate_from'] -ne '') { $G.txtQuality.Text = (T 'Quality of the samples [average / worst]:') + ' ' + $q }
        else { $G.txtQuality.Text = (T 'Probe quality [average / worst]:') + ' ' + $q }
    }
    else { $G.txtQuality.Text = '' }
    $reel = [string]$st['reel']
    $G.btnReel.IsEnabled = ($reel -ne '' -and (Test-Path -LiteralPath $reel))
    $G.ReelPath = $reel

    if ($stage -eq 'encoding') {
        if ($null -ne $G.Engine) {
            # console mode: no captured output, so fall back to ffmpeg/vspipe's progress file
            $pf = Join-Path $G.JobDir 'vprog.txt'
            if ($G.StDur -gt 0 -and (Test-Path -LiteralPath $pf)) {
                $ms = [regex]::Matches((Read-Tail $pf), 'out_time_us=(\d+)')
                if ($ms.Count -gt 0) {
                    $o = [double]$ms[$ms.Count - 1].Groups[1].Value / 1000000.0
                    $G.pb.IsIndeterminate = $false
                    $G.pb.Value = [math]::Min(100.0, 100.0 * $o / $G.StDur)
                    $G.txtPct.Text = (100.0 * $o / $G.StDur).ToString('0.0', $inv) + ' %'
                }
            }
        }
        elseif ($null -eq $G.Enc) { $G.pb.IsIndeterminate = $true }
    }
    elseif ($stage -eq 'probes' -and $detail -match '^(\d+)/(\d+)$') {
        $G.pb.IsIndeterminate = $false
        $G.pb.Value = 100.0 * ([double]$Matches[1] - 1) / [math]::Max(1, [double]$Matches[2])
    }
    elseif ($stage -eq 'approve' -or $stage -eq 'finished' -or $stage -eq 'audio' -or $stage -eq 'muxing') { $G.pb.IsIndeterminate = $false }
    else { $G.pb.IsIndeterminate = $true }
}

function Finish-Run {
    $G.Timer.Stop()
    if ($null -ne $G.Proc) { Drain-Output; $G.Proc.CloseLog() }
    try { Poll-Status } catch { }
    Set-Running $false
    Update-Strip
    $ok = 0
    $fail = 0
    foreach ($it in @($G.JobItems)) {
        if ($it.Status -like 'Done*' -or $it.Status -eq 'Plan ready') { $ok++ }
        elseif ($it.Status -eq 'Failed') { $fail++ }
        elseif ($G.Aborted -and $it.Status -notlike 'Skipped*') { $it.Status = 'Aborted' }
    }
    $G.lvQueue.Items.Refresh()
    if ($G.Analyse) {
        $G.txtNow.Text = ((T 'Plan analysis finished: {0} of {1} ready') -f $ok, @($G.JobItems).Count)
        $G.txtStage.Text = (T 'Select a file and press Edit grain plan. The encode uses the edited plan.')
    }
    else {
        $G.txtNow.Text = ((T 'Finished: {0} of {1} done') -f $ok, @($G.JobItems).Count)
        $G.txtStage.Text = (T 'Each output has a .log next to it with the settings, the quality score and how long every step took.')
        if ($G.RunSaved -gt 0) { $G.txtStage.Text = ((T 'Saved {0} this run.') -f (Format-Size $G.RunSaved)) + ' ' + $G.txtStage.Text }
        if ([string]$G.LastOut -ne '' -and (Test-Path -LiteralPath $G.LastOut)) { $G.btnOpenOut.Visibility = 'Visible'; $G.btnPlayOut.Visibility = 'Visible' }
        $G.TotalSaved = Get-TotalSaved
        Update-Empty
    }
    if ($G.Aborted) { $G.txtNow.Text = (T 'Aborted') }
    $G.pb.IsIndeterminate = $false
    if (-not $G.Aborted) { $G.pb.Value = 100 }
    Clear-LiveSlots $true
    Append-Log ('==== ' + $G.txtNow.Text + ' at ' + (Get-Date -Format 'HH:mm:ss') + " ====`r`n")
    Show-Details
    # when done: the window counts down, with a Cancel button
    $act = $DoneValues[[math]::Max(0, $G.cbDone.SelectedIndex)]
    if (-not $G.Analyse -and -not $G.Aborted -and $act -ne 'none' -and $ok -gt 0) {
        $G.DoneAction = $act
        $G.DoneAt = (Get-Date).AddSeconds([math]::Max(10, [int](To-Num $G.Cfg['AUTO_WAIT'])))
        $G.dpDone.Visibility = 'Visible'
        $G.Timer.Start()
    }
}

function Update-DoneCountdown {
    if ($null -eq $G.DoneAt) { return }
    $left = [int][math]::Ceiling(($G.DoneAt - (Get-Date)).TotalSeconds)
    $word = 'Sleep'
    if ($G.DoneAction -eq 'shutdown') { $word = 'Shut down' }
    $G.txtDone.Text = ('{0} in {1} s' -f $word, [math]::Max(0, $left))
    if ($left -gt 0) { return }
    $G.DoneAt = $null
    $G.dpDone.Visibility = 'Collapsed'
    $G.Timer.Stop()
    if ($G.DoneAction -eq 'shutdown') {
        Start-Process -FilePath 'shutdown.exe' -ArgumentList '/s /t 30 /c "RazAV1 finished. Run: shutdown /a to cancel."' -WindowStyle Hidden
    }
    else {
        [void][System.Windows.Forms.Application]::SetSuspendState([System.Windows.Forms.PowerState]::Suspend, $false, $false)
    }
}

function On-Tick {
    $G.Tick++
    try {
        if ($G.Running) {
            Drain-Output
            if ($G.StatsDirty -or ($G.Tick % 4) -eq 0) { Update-Stats; Update-Strip }
            if (($G.Tick % 4) -eq 1 -and $null -ne $G.JobDir) { Poll-Status }
            $exited = $false
            if ($null -ne $G.Proc) { $exited = $G.Proc.Exited }
            elseif ($null -ne $G.Engine) { $exited = $G.Engine.HasExited }
            if ($exited) {
                if ($null -eq $G.ExitSeen) { $G.ExitSeen = Get-Date }
                $pipesDone = ($null -eq $G.Proc) -or $G.Proc.Done
                if ($pipesDone -or ((Get-Date) - $G.ExitSeen).TotalSeconds -gt 5) { Finish-Run }
            }
        }
        Update-DoneCountdown
    }
    catch { Write-LogFile 'errors.log' ('tick: ' + $_.Exception.ToString()) }
}

# ---- 1.1: Pause / Resume [every process of the engine is frozen and thawed] ----
$SuspendSource = @'
using System;
using System.Runtime.InteropServices;
public static class Av1Suspend
{
    [DllImport("ntdll.dll")] static extern int NtSuspendProcess(IntPtr h);
    [DllImport("ntdll.dll")] static extern int NtResumeProcess(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(int access, bool inherit, int pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    public static bool Set(int pid, bool suspend)
    {
        IntPtr h = OpenProcess(0x0800, false, pid);
        if (h == IntPtr.Zero) { return false; }
        try { return (suspend ? NtSuspendProcess(h) : NtResumeProcess(h)) == 0; }
        finally { CloseHandle(h); }
    }
}
'@

# The engine and everything it started [encoder, vspipe, ffmpeg, audio worker, watcher], console hosts left out
function Get-EngineTree {
    $root = 0
    try { if ($null -ne $G.Proc) { $root = $G.Proc.P.Id } elseif ($null -ne $G.Engine) { $root = $G.Engine.Id } } catch { }
    if ($root -le 0) { return @() }
    $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name -ErrorAction SilentlyContinue)
    $kids = @{}
    foreach ($p in $all) {
        $pp = [int]$p.ParentProcessId
        if (-not $kids.ContainsKey($pp)) { $kids[$pp] = New-Object System.Collections.Generic.List[object] }
        $kids[$pp].Add($p)
    }
    $out = New-Object System.Collections.Generic.List[int]
    $todo = New-Object System.Collections.Generic.Queue[int]
    $todo.Enqueue($root)
    $seen = @{}
    while ($todo.Count -gt 0) {
        $id = $todo.Dequeue()
        if ($seen.ContainsKey($id)) { continue }
        $seen[$id] = $true
        $out.Add($id)
        if ($kids.ContainsKey($id)) {
            foreach ($c in $kids[$id]) { if ([string]$c.Name -ne 'conhost.exe') { $todo.Enqueue([int]$c.ProcessId) } }
        }
    }
    return , $out.ToArray()
}

function Get-PausedCount { if ($null -eq $G.PausedPids) { return 0 }; return @($G.PausedPids | Where-Object { $null -ne $_ }).Count }

function Switch-Pause {
    # a second press within 2 s [a double click, or Enter/Space on the focused button] is ignored
    if ($null -ne $G.PauseAt -and ((Get-Date) - $G.PauseAt).TotalSeconds -lt 2) { return }
    $G.PauseAt = Get-Date
    Add-CachedType 'Av1Suspend' $SuspendSource
    if ((Get-PausedCount) -gt 0) {
        foreach ($id in @($G.PausedPids)) { if ($null -ne $id) { try { [void][Av1Suspend]::Set([int]$id, $false) } catch { } } }
        $G.PausedPids = @()
        $G.btnPause.Content = (T 'Pause')
        Append-Log ("---- Resumed at " + (Get-Date -Format 'HH:mm:ss') + " ----`r`n")
        return
    }
    # Get-EngineTree hands back one array; wrapping it in @() again would make a list holding that array
    $ids = Get-EngineTree
    if ($null -eq $ids -or $ids.Count -eq 0) { Gui-Msg 'The engine could not be found, so it cannot be paused.'; return }
    $done = New-Object System.Collections.Generic.List[int]
    foreach ($id in $ids) { try { if ([Av1Suspend]::Set([int]$id, $true)) { $done.Add([int]$id) } } catch { } }
    if ($done.Count -eq 0) { Gui-Msg 'Windows did not allow the encode to be paused.'; return }
    $G.PausedPids = $done.ToArray()
    $G.btnPause.Content = (T 'Resume')
    Append-Log ("---- Paused at " + (Get-Date -Format 'HH:mm:ss') + " [" + $done.Count + " processes frozen]: the encode continues exactly here when you press Resume. ----`r`n")
}

function Stop-Engine {
    $G.Aborted = $true
    if ((Get-PausedCount) -gt 0) {
        Add-CachedType 'Av1Suspend' $SuspendSource
        foreach ($id in @($G.PausedPids)) { if ($null -ne $id) { try { [void][Av1Suspend]::Set([int]$id, $false) } catch { } } }
        $G.PausedPids = @()
    }
    if ($null -ne $G.JobDir) { try { [System.IO.File]::WriteAllText((Join-Path $G.JobDir 'stop.flag'), 'stop') } catch { } }
    if ($null -ne $G.Proc) { $G.Proc.Kill() }
    elseif ($null -ne $G.Engine) {
        try { Start-Process -FilePath 'taskkill.exe' -ArgumentList ('/T /F /PID ' + $G.Engine.Id) -WindowStyle Hidden -Wait } catch { }
    }
    Append-Log ("`r`n==== Aborted by you at " + (Get-Date -Format 'HH:mm:ss') + " ====`r`n")
}

# ---------------------------------------------------------------------------------------------
# v7 grain plan editor
# ---------------------------------------------------------------------------------------------
$LevelColors = @('#3A3F47', '#24466E', '#215296', '#1F5FBF', '#2E72CF', '#3D85E0', '#619DE9', '#86B6F2', '#ACCCF6', '#D3E3FA')

function New-Brush([string]$hex) {
    $b = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($hex))
    $b.Freeze()
    return $b
}

function Format-Tc([double]$sec) {
    $ts = [timespan]::FromSeconds([math]::Max(0, $sec))
    return ('{0}:{1:00}:{2:00}.{3}' -f [math]::Floor($ts.TotalHours), $ts.Minutes, $ts.Seconds, [math]::Floor($ts.Milliseconds / 100))
}

function Read-PlanRows([string]$path) {
    $rows = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $path)) { return , $rows }
    $lines = [System.IO.File]::ReadAllLines($path)
    for ($i = 1; $i -lt $lines.Count; $i++) {
        $f = $lines[$i].Split(',')
        if ($f.Count -lt 5) { continue }
        $rows.Add(@($f[0].Trim(), $f[1].Trim(), $f[2].Trim(), [int](To-Num $f[3]), [int](To-Num $f[4])))
    }
    return , $rows
}

function Update-PlanRow($r) {
    $r.Changed = ''
    if ($r.Level -ne $r.OrigLevel -or $r.Iso -ne $r.OrigIso) { $r.Changed = ('was {0} / {1}' -f $r.OrigLevel, $r.OrigIso) }
}

function Draw-Plan {
    $E = $G.PE
    $cv = $E.cvTime
    $cv.Children.Clear()
    $W = $cv.ActualWidth
    $H = $cv.ActualHeight
    if ($W -lt 20 -or $H -lt 20 -or $E.Dur -le 0) { return }
    $sel = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($r in @($E.lv.SelectedItems)) { [void]$sel.Add([int]$r.N) }
    $top = 8.0
    foreach ($r in $E.Rows) {
        $x = $r.Start / $E.Dur * $W
        $w = [math]::Max(1.0, ($r.End - $r.Start) / $E.Dur * $W)
        $h = ($H - $top - 2) * (0.12 + 0.88 * $r.Level / [double]$LevelMax)
        $rc = New-Object System.Windows.Shapes.Rectangle
        $rc.Width = $w
        $rc.Height = $h
        $rc.Fill = $E.Brushes[$r.Level]
        [System.Windows.Controls.Canvas]::SetLeft($rc, $x)
        [System.Windows.Controls.Canvas]::SetTop($rc, $H - $h)
        [void]$cv.Children.Add($rc)
        if ($sel.Contains([int]$r.N)) {
            $mk = New-Object System.Windows.Shapes.Rectangle
            $mk.Width = $w
            $mk.Height = 4
            $mk.Fill = $E.SelBrush
            [System.Windows.Controls.Canvas]::SetLeft($mk, $x)
            [System.Windows.Controls.Canvas]::SetTop($mk, 1)
            [void]$cv.Children.Add($mk)
            $ov = New-Object System.Windows.Shapes.Rectangle
            $ov.Width = $w
            $ov.Height = $H - $top
            $ov.Fill = $E.SelShade
            [System.Windows.Controls.Canvas]::SetLeft($ov, $x)
            [System.Windows.Controls.Canvas]::SetTop($ov, $top)
            [void]$cv.Children.Add($ov)
        }
    }
    # time ruler
    $tk = $E.cvTicks
    $tk.Children.Clear()
    $step = 600.0
    if ($E.Dur -lt 1800) { $step = 300.0 }
    if ($E.Dur -gt 9000) { $step = 1200.0 }
    for ($t = 0.0; $t -lt $E.Dur; $t += $step) {
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = (Format-Dur $t).Substring(0, (Format-Dur $t).Length - 3)
        $tb.FontSize = 10.5
        $tb.Foreground = $E.DimBrush
        [System.Windows.Controls.Canvas]::SetLeft($tb, $t / $E.Dur * $W)
        [void]$tk.Children.Add($tb)
    }
    # share of the film per level
    $share = New-Object double[] ($LevelMax + 1)
    foreach ($r in $E.Rows) { $share[$r.Level] += ($r.End - $r.Start) }
    $parts = @()
    for ($L = 0; $L -le $LevelMax; $L++) { if ($share[$L] -gt 0) { $parts += ('L{0} {1}%' -f $L, [math]::Round(100.0 * $share[$L] / $E.Dur)) } }
    $E.txtShare.Text = ($parts -join '   ') + ('    |    {0} scenes, {1} changed by hand' -f $E.Rows.Count, @($E.Rows | Where-Object { $_.Changed -ne '' }).Count)
}

function Get-RowIndexAt([double]$x) {
    $E = $G.PE
    $W = $E.cvTime.ActualWidth
    if ($W -le 0) { return -1 }
    $t = [math]::Max(0.0, [math]::Min($E.Dur - 0.001, $x / $W * $E.Dur))
    $lo = 0
    $hi = $E.Rows.Count - 1
    while ($lo -lt $hi) {
        $mid = [int][math]::Floor(($lo + $hi + 1) / 2)
        if ($E.Rows[$mid].Start -le $t) { $lo = $mid } else { $hi = $mid - 1 }
    }
    return $lo
}

function Select-PlanRange([int]$a, [int]$b, [bool]$add) {
    $E = $G.PE
    $lo = [math]::Min($a, $b)
    $hi = [math]::Max($a, $b)
    $E.Syncing = $true
    try {
        if (-not $add) { $E.lv.SelectedItems.Clear() }
        for ($i = $lo; $i -le $hi; $i++) { if (-not $E.lv.SelectedItems.Contains($E.Rows[$i])) { [void]$E.lv.SelectedItems.Add($E.Rows[$i]) } }
    }
    finally { $E.Syncing = $false }
    $E.lv.ScrollIntoView($E.Rows[$b])
    On-PlanSelection
}

function On-PlanSelection {
    $E = $G.PE
    Draw-Plan
    $sel = @($E.lv.SelectedItems)
    if ($sel.Count -eq 0) { $E.txtSel.Text = ''; return }
    $len = 0.0
    foreach ($r in $sel) { $len += ($r.End - $r.Start) }
    $first = $sel[0]
    if ($sel.Count -eq 1) {
        $E.txtSel.Text = ((T 'Scene {0}: {1} to {2} [{3} s], grain {4}, level {5}, ISO {6}') -f $first.N, $first.StartText, $first.EndText, [math]::Round($len, 1), $first.NoiseText, $first.Level, $first.Iso)
    }
    else { $E.txtSel.Text = ('{0} scenes selected, {1} of film' -f $sel.Count, (Format-Dur $len)) }
    $E.Loading = $true
    try {
        $E.cbLevel.SelectedIndex = $first.Level
        $E.cbIso.SelectedIndex = [array]::IndexOf([int[]]$IsoLadder, (Snap-Iso ([int]$first.Iso)))
    }
    finally { $E.Loading = $false }
    $E.ThumbWant = ($first.Start + $first.End) / 2.0
    $E.ThumbTimer.Stop()
    $E.ThumbTimer.Start()
}

function Update-PlanThumb {
    $E = $G.PE
    $E.ThumbTimer.Stop()
    if ($E.ThumbBusy) { $E.ThumbTimer.Start(); return }
    $t = $E.ThumbWant
    if ($t -lt 0) { return }
    $E.ThumbWant = -1.0
    $E.ThumbBusy = $true
    try {
        $E.txtThumb.Text = (T 'Loading...')
        $png = Join-Path $env:TEMP ('av1_thumb_' + $PID + '.png')
        $ff = (Get-Command ffmpeg -ErrorAction Stop).Source
        $r = Invoke-Native $ff @('-hide_banner', '-v', 'error', '-nostdin', '-y', '-ss', $t.ToString('0.###', $inv), '-i', $E.Item.Path, '-frames:v', '1', '-vf', 'scale=640:-2', $png)
        if ($r.Code -eq 0 -and (Test-Path -LiteralPath $png)) {
            $bytes = [System.IO.File]::ReadAllBytes($png)
            $bi = New-Object System.Windows.Media.Imaging.BitmapImage
            $bi.BeginInit()
            $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            $bi.StreamSource = New-Object System.IO.MemoryStream (, $bytes)
            $bi.EndInit()
            $bi.Freeze()
            $E.imgThumb.Source = $bi
            $E.txtThumb.Text = ''
        }
        else { $E.txtThumb.Text = (T 'No preview frame') }
    }
    catch { $E.txtThumb.Text = (T 'No preview frame') }
    finally { $E.ThumbBusy = $false }
    if ($E.ThumbWant -ge 0) { $E.ThumbTimer.Start() }
}

# 1.1: when a scene's level changes, the grain removed changes with the square of the strength, and the ISO
# [which grows with the grain energy] follows it. Level 0 puts back nothing.
function Get-FollowIso([int]$iso, [int]$from, [int]$to) {
    if ($to -le 0) { return 25 }
    if ($from -le 0 -or $iso -le 25) { return (Quant-Iso (400.0 * [math]::Pow($HLadder[$to] / $HLadder[7], 2))) }
    return (Quant-Iso ($iso * [math]::Pow($HLadder[$to] / $HLadder[$from], 2)))
}

function Set-PlanLevel($rows, [int]$level, [int]$iso) {
    $E = $G.PE
    foreach ($r in @($rows)) {
        $L = [math]::Min($LevelMax, [math]::Max(0, $level))
        if ($iso -gt 0) { $r.Iso = $iso }
        elseif ($E.chkIsoFollow.IsChecked) { $r.Iso = Get-FollowIso $r.Iso $r.Level $L }
        $r.Level = $L
        Update-PlanRow $r
    }
    $E.Dirty = $true
    $E.txtPlanStatus.Text = (T 'Not saved yet.')
    $E.lv.Items.Refresh()
    On-PlanSelection
}

function Step-PlanLevels([int]$delta) {
    $E = $G.PE
    foreach ($r in $E.Rows) {
        $nl = [math]::Min($LevelMax, [math]::Max(0, $r.Level + $delta))
        if ($E.chkIsoFollow.IsChecked) { $r.Iso = Get-FollowIso $r.Iso $r.Level $nl }
        $r.Level = $nl
        Update-PlanRow $r
    }
    $E.Dirty = $true
    $E.txtPlanStatus.Text = (T 'Not saved yet.')
    $E.lv.Items.Refresh()
    On-PlanSelection
}

function Save-Plan {
    $E = $G.PE
    $orig = Join-Path $E.Dir 'plan_original.csv'
    if (-not (Test-Path -LiteralPath $orig)) { Copy-Item -LiteralPath $E.Csv -Destination $orig -Force }
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add($PlanHeader)
    foreach ($r in $E.Rows) { $out.Add(('{0},{1},{2},{3},{4}' -f $r.StartRaw, $r.EndRaw, $r.NoiseRaw, $r.Level, $r.Iso)) }
    [System.IO.File]::WriteAllLines($E.Csv, $out.ToArray())
    # the encode rebuilds these from the plan
    foreach ($f in @('grain_timed.tbl')) { Remove-Item -LiteralPath (Join-Path $E.Dir $f) -Force -ErrorAction SilentlyContinue }
    $E.Dirty = $false
    $E.txtPlanStatus.Text = ((T 'Saved at {0}. The analysed plan is kept as plan_original.csv.') -f (Get-Date -Format 'HH:mm:ss'))
}

function Show-PlanEditor($it) {
    $pd = Get-PlanDir $it
    $csv = Join-Path $pd 'plan.csv'
    if (-not (Test-Path -LiteralPath $csv)) { Gui-Msg 'This file has no grain plan yet. Press Analyse plan first [or encode it once in adaptive mode].'; return }
    $hdr = ''
    try { $hdr = ([System.IO.File]::ReadAllLines($csv) | Select-Object -First 1).Trim() } catch { }
    if ($hdr -ne $PlanHeader) { Gui-Msg 'This grain plan was made by an older version; its levels and ISO mean something else now. Press Analyse plan to make it again [the scene scan is reused, so it is quick], or just encode: the plan is made again then.'; return }
    $w = Load-Xaml $PlanXaml
    $w.Owner = $G.Win
    $E = @{ Win = $w; Item = $it; Dir = $pd; Csv = $csv; Dirty = $false; Loading = $false; Syncing = $false; ThumbBusy = $false; ThumbWant = -1.0; Anchor = 0; Dragging = $false }
    foreach ($n in @('txtFile', 'spLegend', 'cvTime', 'cvTicks', 'txtShare', 'lvSeg', 'imgThumb', 'txtThumb', 'txtSel', 'cbLevel', 'cbIso', 'btnApply', 'chkIsoFollow', 'btnPlus', 'btnMinus', 'btnRevert', 'btnPlanClose', 'btnPlanSave', 'txtPlanStatus')) { $E[$n] = $w.FindName($n) }
    $E.lv = $E.lvSeg
    $E.Brushes = @($LevelColors | ForEach-Object { New-Brush $_ })
    $E.SelBrush = New-Brush (Theme-Hex '#E8EEF8')
    $E.SelShade = New-Brush '#22FFFFFF'
    $E.DimBrush = New-Brush (Theme-Hex '#6E7580')
    $G.PE = $E

    $cur = Read-PlanRows $csv
    $orig = Read-PlanRows (Join-Path $pd 'plan_original.csv')
    if ($orig.Count -ne $cur.Count) { $orig = $cur }
    $E.Rows = New-Object System.Collections.ObjectModel.ObservableCollection[object]
    for ($i = 0; $i -lt $cur.Count; $i++) {
        $c = $cur[$i]
        $s0 = To-Num $c[0]
        $s1 = To-Num $c[1]
        $r = New-Object PSObject -Property ([ordered]@{
                N = $i + 1; Start = $s0; End = $s1; StartRaw = $c[0]; EndRaw = $c[1]; NoiseRaw = $c[2]
                StartText = (Format-Tc $s0); EndText = (Format-Tc $s1); LenText = ([math]::Round($s1 - $s0, 1)).ToString('0.0', $inv) + ' s'
                NoiseText = (To-Num $c[2]).ToString('0.00', $inv); Level = [int]$c[3]; Iso = [int]$c[4]
                OrigLevel = [int]$orig[$i][3]; OrigIso = [int]$orig[$i][4]; Changed = ''
            })
        Update-PlanRow $r
        $E.Rows.Add($r)
    }
    if ($E.Rows.Count -eq 0) { Gui-Msg 'plan.csv has no scenes.'; return }
    $E.Dur = $E.Rows[$E.Rows.Count - 1].End
    $E.txtFile.Text = $it.Name + '   |   ' + $pd
    $E.lv.ItemsSource = $E.Rows
    for ($L = 0; $L -le $LevelMax; $L++) {
        [void]$E.cbLevel.Items.Add([string]$L)
        $sp = New-Object System.Windows.Controls.StackPanel
        $sp.Orientation = [System.Windows.Controls.Orientation]::Horizontal
        $sp.Margin = New-Object System.Windows.Thickness(10, 0, 0, 0)
        $sw = New-Object System.Windows.Shapes.Rectangle
        $sw.Width = 12; $sw.Height = 12; $sw.RadiusX = 2; $sw.RadiusY = 2; $sw.Fill = $E.Brushes[$L]; $sw.Margin = New-Object System.Windows.Thickness(0, 0, 5, 0)
        $lb = New-Object System.Windows.Controls.TextBlock
        $lb.Text = 'L' + $L
        if ($L -eq 0) { $lb.Text = 'L0 none' }
        $lb.FontSize = 11
        $lb.Foreground = $E.DimBrush
        [void]$sp.Children.Add($sw)
        [void]$sp.Children.Add($lb)
        [void]$E.spLegend.Children.Add($sp)
    }
    foreach ($v in $IsoLadder) { [void]$E.cbIso.Items.Add([string]$v) }
    $E.cbLevel.SelectedIndex = 7
    $E.cbIso.SelectedIndex = [array]::IndexOf([int[]]$IsoLadder, 400)
    $E.txtPlanStatus.Text = (T 'Changes are saved to plan.csv; the encode builds the denoise commands and timed grain table from it.')

    $E.ThumbTimer = New-Object System.Windows.Threading.DispatcherTimer
    $E.ThumbTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $E.ThumbTimer.Add_Tick({ Update-PlanThumb })

    $E.cvTime.Add_SizeChanged({ Draw-Plan })
    $E.cvTime.Add_MouseLeftButtonDown({
            param($s, $e)
            $G.PE.cvTime.CaptureMouse() | Out-Null
            $i = Get-RowIndexAt ($e.GetPosition($G.PE.cvTime).X)
            if ($i -lt 0) { return }
            $mods = [System.Windows.Input.Keyboard]::Modifiers
            if (($mods -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0) { Select-PlanRange $G.PE.Anchor $i $false }
            elseif (($mods -band [System.Windows.Input.ModifierKeys]::Control) -ne 0) {
                $r = $G.PE.Rows[$i]
                if ($G.PE.lv.SelectedItems.Contains($r)) { [void]$G.PE.lv.SelectedItems.Remove($r) } else { [void]$G.PE.lv.SelectedItems.Add($r) }
                $G.PE.Anchor = $i
            }
            else { $G.PE.Anchor = $i; Select-PlanRange $i $i $false }
            $G.PE.Dragging = $true
            $G.PE.LastDrag = $i
        })
    $E.cvTime.Add_MouseMove({
            param($s, $e)
            if (-not $G.PE.Dragging) { return }
            $i = Get-RowIndexAt ($e.GetPosition($G.PE.cvTime).X)
            if ($i -ge 0 -and $i -ne $G.PE.LastDrag) { $G.PE.LastDrag = $i; Select-PlanRange $G.PE.Anchor $i $false }
        })
    $E.cvTime.Add_MouseLeftButtonUp({ $G.PE.Dragging = $false; $G.PE.cvTime.ReleaseMouseCapture() })
    $E.lv.Add_SelectionChanged({
            if ($G.PE.Syncing) { return }
            $sel = @($G.PE.lv.SelectedItems)
            if ($sel.Count -eq 1) { $G.PE.Anchor = [int]$sel[0].N - 1 }
            On-PlanSelection
        })
    $E.lv.Add_PreviewKeyDown({
            param($s, $e)
            $k = [string]$e.Key
            if ($k -match '^(D|NumPad)([0-9])$') {
                $sel = @($G.PE.lv.SelectedItems)
                if ($sel.Count -gt 0) { Set-PlanLevel $sel ([int]$Matches[2]) 0 }
                $e.Handled = $true
            }
        })
    $E.cbLevel.Add_SelectionChanged({
            if ($G.PE.Loading -or -not $G.PE.chkIsoFollow.IsChecked -or $G.PE.cbLevel.SelectedIndex -lt 0) { return }
            $G.PE.Loading = $true
            $first = @($G.PE.lv.SelectedItems) | Select-Object -First 1
            try {
                if ($null -ne $first) { $fi = Get-FollowIso $first.Iso $first.Level $G.PE.cbLevel.SelectedIndex } else { $fi = Get-FollowIso 400 7 $G.PE.cbLevel.SelectedIndex }
                $G.PE.cbIso.SelectedIndex = [array]::IndexOf([int[]]$IsoLadder, [int](Snap-Iso ([math]::Max(100, $fi))))
            }
            finally { $G.PE.Loading = $false }
        })
    $E.btnApply.Add_Click({
            $sel = @($G.PE.lv.SelectedItems)
            if ($sel.Count -eq 0) { $G.PE.txtPlanStatus.Text = (T 'Select one or more scenes first.'); return }
            # with Grain follows the level, every scene keeps its own grain [scaled]; otherwise the chosen ISO
            $iso = 0
            if (-not $G.PE.chkIsoFollow.IsChecked) { $iso = [int]$IsoLadder[[math]::Max(0, $G.PE.cbIso.SelectedIndex)] }
            Set-PlanLevel $sel $G.PE.cbLevel.SelectedIndex $iso
        })
    $E.btnPlus.Add_Click({ Step-PlanLevels 1 })
    $E.btnMinus.Add_Click({ Step-PlanLevels -1 })
    $E.btnRevert.Add_Click({
            foreach ($r in $G.PE.Rows) { $r.Level = $r.OrigLevel; $r.Iso = $r.OrigIso; Update-PlanRow $r }
            $G.PE.Dirty = $true
            $G.PE.txtPlanStatus.Text = (T 'Back to the analysed plan. Not saved yet.')
            $G.PE.lv.Items.Refresh()
            Draw-Plan
        })
    $E.btnPlanSave.Add_Click({ Save-Plan })
    $E.btnPlanClose.Add_Click({ $G.PE.Win.Close() })
    $w.Add_Closing({
            param($s, $e)
            if (-not $G.PE.Dirty) { return }
            $ans = Show-Ask 'Grain plan' 'Save the changes to the grain plan?' @('Yes', 'No', 'Cancel')
            if ($ans -eq 'Yes') { Save-Plan }
            elseif ($ans -eq 'Cancel') { $e.Cancel = $true }
        })
    $w.Add_ContentRendered({ Draw-Plan })
    [void]$w.ShowDialog()
    $G.PE.ThumbTimer.Stop()
    Show-Details
}

# vspipe to test from the Settings window: the portable one when it exists, else what is typed in the box
function Get-SettingsVspipe {
    $b = Get-Bundle $G.Here
    if ($b.Vspipe -ne '') { return $b.Vspipe }
    return $G.S_tbVs.Text
}

# rc8: what the last Test GPU decode chose, per codec [h264=auto;hevc=on]
function Get-HwDecNote([string]$test) {
    if ($test -eq '') { return (T 'Not tested yet: the CPU decodes the films.') }
    # rc9: rc7's single pass or fail says nothing per codec
    if ($test -eq 'pass' -or $test -eq 'fail') { return (T 'Tested with an older version: press Test GPU decode again. Until then the CPU decodes.') }
    $parts = @()
    foreach ($kv in $test.Split(';')) {
        $f = $kv.Split('=')
        if ($f.Count -ne 2) { continue }
        $name = 'H.264'; if ($f[0] -eq 'hevc') { $name = 'HEVC' }
        switch ($f[1]) {
            'auto' { $parts += ((T '{0}: the GPU decodes [Auto and On]') -f $name) }
            'on' { $parts += ((T '{0}: the GPU only on On [slower here or saves little CPU]') -f $name) }
            default { $parts += ((T '{0}: the CPU decodes [the GPU decode did not work]') -f $name) }
        }
    }
    return ($parts -join '   ')
}

# rc13: Settings is the App settings page. The button opens that page.
function Show-Settings {
    $G.tabPages.SelectedItem = $G.tabApp
}

# Builds the App settings page [again]: the same settings as the old window, read from av1_config.ini
function Build-SettingsPage {
    $w = Load-Xaml $SettingsXaml
    $G.SW = $w
    foreach ($n in @('tbSvt', 'tbTables', 'tbVs', 'tbDevice', 'tbLang', 'tbWait', 'cbDefProfile', 'txtVsResult', 'btnSvt', 'btnTables', 'btnVs', 'btnCheckVs', 'btnGpu', 'btnSave', 'btnCancel',
            'txtPack', 'btnPack', 'btnSvtCheck', 'btnSvtInstall', 'btnSvtBack', 'chkQuality', 'chkConsole', 'cbParallel', 'btnDnSpeed', 'btnHwDec', 'cbHwDec', 'txtHwDec', 'hdSvt', 'hdTables', 'hdVs',  'cbScale', 'cbLang', 'cbDefAudFormat', 'cbDefAudCh', 'chkDefAudNorm', 'cbDefAudLoud', 'cbDefAudDialog', 'cbDefCrop', 'tbDefOutDir', 'tbDefOutName', 'cbDefOutExists')) { $G['S_' + $n] = $w.FindName($n) }
    $G.Raw = Get-Config $G.Here
    $G.S_tbSvt.Text = $G.Raw['SVT_EXE']
    $G.S_tbTables.Text = $G.Raw['DIR_TABLES']
    $G.S_tbVs.Text = $G.Raw['VSPIPE']
    # v7: a portable pack folder that has files wins over these paths, so show what is really used
    $b = Get-Bundle $G.Here
    $G.S_PackSvt = ($b.Svt -ne '')
    $G.S_PackTables = ($b.TableCount -gt 0)
    $G.S_PackVs = ($b.Vspipe -ne '')
    if ($G.S_PackSvt) { $G.S_tbSvt.Text = $b.Svt; $G.S_tbSvt.IsEnabled = $false; $G.S_btnSvt.IsEnabled = $false; $G.S_hdSvt.Text = (T 'SVTAV1ENCAPP.EXE  [in use: the portable pack, bin folder]') }
    if ($G.S_PackTables) { $G.S_tbTables.Text = $b.Tables; $G.S_tbTables.IsEnabled = $false; $G.S_btnTables.IsEnabled = $false; $G.S_hdTables.Text = ((T 'GRAIN TABLES FOLDER  [in use: the portable pack, tables folder, {0} tables]') -f $b.TableCount) }
    if ($G.S_PackVs) { $G.S_tbVs.Text = $b.Vspipe; $G.S_tbVs.IsEnabled = $false; $G.S_btnVs.IsEnabled = $false; $G.S_hdVs.Text = (T 'VSPIPE  [in use: the portable pack, vs folder]') }
    $G.S_tbDevice.Text = $G.Raw['KNLM_DEVICE']
    $G.S_tbLang.Text = $G.Raw['PREF_LANG']
    $G.S_tbWait.Text = $G.Raw['AUTO_WAIT']
    $G.S_chkQuality.IsChecked = ([string]$G.Raw['QUALITY'] -ne '0')
    $G.S_chkConsole.IsChecked = ([string]$G.Raw['GUI_CONSOLE'] -eq '1')
    # 1.2.0: encodes side by side [auto shows what it picks on this PC]
    [void]$G.S_cbParallel.Items.Add(((T 'Auto  [{0} on this PC]') -f (Get-ParallelWorkers 'auto' 'max')))
    [void]$G.S_cbParallel.Items.Add((T '1  [one encode, as before 1.2]'))
    foreach ($pv in @('2', '3', '4', '6', '8')) { [void]$G.S_cbParallel.Items.Add($pv) }
    $G.S_cbParallel.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.parallel.Values, (Get-Choice 'parallel' $G.Raw['ENC_PARALLEL'])))
    # rc7: GPU decode, and what the last test found
    [void]$G.S_cbHwDec.Items.Add((T 'Auto  [where the test found it faster and lighter]'))
    [void]$G.S_cbHwDec.Items.Add((T 'On  [wherever it works]'))
    [void]$G.S_cbHwDec.Items.Add((T 'Off  [the CPU decodes]'))
    $G.S_cbHwDec.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.hw_decode.Values, (Get-Choice 'hw_decode' $G.Raw['HW_DECODE'])))
    $G.S_txtHwDec.Text = Get-HwDecNote ([string]$G.Raw['HW_DECODE_TEST'])
    $G.Langs = Get-Languages
    foreach ($lg in $G.Langs) { [void]$G.S_cbLang.Items.Add($lg[1]) }
    $G.S_cbLang.SelectedIndex = 0
    for ($q = 0; $q -lt $G.Langs.Count; $q++) { if ($G.Langs[$q][0] -eq [string]$G.Raw['UI_LANG']) { $G.S_cbLang.SelectedIndex = $q } }
    [void]$G.S_cbScale.Items.Add((T 'Auto  [follows the window]'))
    foreach ($z in $UiScales) { [void]$G.S_cbScale.Items.Add([string]$z + ' %') }
    foreach ($t in @('Opus', 'Keep the original')) { [void]$G.S_cbDefAudFormat.Items.Add((T $t)) }
    $G.S_cbDefAudFormat.SelectedIndex = [int]([string]$G.Raw['DEF_AUDIO_FORMAT'] -eq 'copy')
    foreach ($t in @('Auto  [7.1 becomes 5.1]', 'Keep the channels', 'Stereo')) { [void]$G.S_cbDefAudCh.Items.Add((T $t)) }
    $G.S_cbDefAudCh.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.audio_channels.Values, [string]$G.Raw['DEF_AUDIO_CHANNELS']))
    $G.S_chkDefAudNorm.IsChecked = ([string]$G.Raw['DEF_AUDIO_NORM'] -ne '0')
    foreach ($t in $AudLoudNames) { [void]$G.S_cbDefAudLoud.Items.Add((T $t)) }
    $G.S_cbDefAudLoud.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$AudLouds, [string]$G.Raw['DEF_AUDIO_LOUDNESS']))
    foreach ($t in $AudDialogNames) { [void]$G.S_cbDefAudDialog.Items.Add((T $t)) }
    $G.S_cbDefAudDialog.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$AudDialogs, [string]$G.Raw['DEF_AUDIO_DIALOGUE']))
    foreach ($t in @('Auto  [remove black bars]', 'Off')) { [void]$G.S_cbDefCrop.Items.Add((T $t)) }
    $G.S_cbDefCrop.SelectedIndex = [int]([string]$G.Raw['DEF_CROP'] -eq 'off')
    $G.S_tbDefOutDir.Text = [string]$G.Raw['DEF_OUT_DIR']
    $G.S_tbDefOutName.Text = [string]$G.Raw['DEF_OUT_NAME']
    foreach ($t in @('Add a number', 'Skip the file', 'Replace it')) { [void]$G.S_cbDefOutExists.Items.Add((T $t)) }
    $G.S_cbDefOutExists.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices.out_exists.Values, [string]$G.Raw['DEF_OUT_EXISTS']))
    if ([string]$G.Raw['UI_SCALE'] -eq 'auto') { $G.S_cbScale.SelectedIndex = 0 }
    else { $G.S_cbScale.SelectedIndex = 1 + [math]::Max(0, [array]::IndexOf([int[]]$UiScales, [int](To-Num $G.Raw['UI_SCALE']))) }
    $G.S_txtPack.Text = Get-PackStatus $G.Here
    foreach ($p in $G.Profiles) { [void]$G.S_cbDefProfile.Items.Add($p['name']) }
    $G.S_cbDefProfile.SelectedItem = $G.Cfg['DEFAULT_PROFILE']
    if ($G.S_cbDefProfile.SelectedIndex -lt 0) { $G.S_cbDefProfile.SelectedIndex = 0 }
    if ($G.HasVs) { $G.S_txtVsResult.Text = (T 'VapourSynth is ready:') + ' ' + $G.VsNote } else { $G.S_txtVsResult.Text = (T 'VapourSynth:') + ' ' + $G.VsNote }

    $G.S_btnSvt.Add_Click({
            $d = New-Object Microsoft.Win32.OpenFileDialog
            $d.Filter = 'SvtAv1EncApp.exe|SvtAv1EncApp*.exe|Programs|*.exe'
            if ($d.ShowDialog() -eq $true) { $G.S_tbSvt.Text = $d.FileName }
        })
    $G.S_btnVs.Add_Click({
            $d = New-Object Microsoft.Win32.OpenFileDialog
            $d.Filter = 'vspipe.exe|vspipe.exe|Programs|*.exe'
            if ($d.ShowDialog() -eq $true) { $G.S_tbVs.Text = $d.FileName }
        })
    $G.S_btnTables.Add_Click({
            $d = New-Object System.Windows.Forms.FolderBrowserDialog
            $d.SelectedPath = $G.S_tbTables.Text
            if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $G.S_tbTables.Text = $d.SelectedPath }
        })
    $G.S_btnCheckVs.Add_Click({
            $G.S_txtVsResult.Text = (T 'Checking...')
            $G.SW.Dispatcher.Invoke([action] { }, [System.Windows.Threading.DispatcherPriority]::Background)
            $t = Test-VapourSynth (Get-SettingsVspipe)
            if ($t[0]) { $G.S_txtVsResult.Text = (T 'Ready:') + ' ' + $t[1] } else { $G.S_txtVsResult.Text = (T 'Not ready:') + ' ' + $t[1] }
        })
    $G.S_btnGpu.Add_Click({
            $G.S_txtVsResult.Text = (T 'Timing KNLMeansCL on each GPU, this takes a few seconds...')
            $G.SW.Dispatcher.Invoke([action] { }, [System.Windows.Threading.DispatcherPriority]::Background)
            $s = Get-GpuSpeeds (Get-SettingsVspipe)
            if ($s.Count -eq 0) { $G.S_txtVsResult.Text = (T 'No GPU ran KNLMeansCL. Check VapourSynth first.'); return }
            $best = $s[0]
            $parts = @()
            foreach ($x in $s) { $parts += ('device {0}: {1} fps' -f $x[0], $x[1]); if ($x[1] -gt $best[1]) { $best = $x } }
            $G.S_tbDevice.Text = [string]$best[0]
            $G.S_txtVsResult.Text = (($parts -join ',  ') + ('.  Using device {0}.' -f $best[0]))
        })
    $G.S_btnHwDec.Add_Click({
            $G.S_txtVsResult.Text = (T 'Testing GPU decode, about half a minute...')
            Pump-Ui
            $r = Test-HwDecode (Get-SettingsVspipe) { param($what) Pump-Ui }
            $res = [string]$r.Result
            if ($res -eq '') { $res = 'h264=fail;hevc=fail' }
            Set-ConfigValue 'HW_DECODE_TEST' $res
            $G.Raw['HW_DECODE_TEST'] = $res
            $G.S_txtVsResult.Text = [string]$r.Text
            $G.S_txtHwDec.Text = Get-HwDecNote $res
        })
    $G.S_btnDnSpeed.Add_Click({
            $n = Get-ParallelWorkers $Choices.parallel.Values[[math]::Max(0, $G.S_cbParallel.SelectedIndex)] 'max'
            $dev = $G.S_tbDevice.Text.Trim()
            if ($dev -notmatch '^\d+$') { $dev = '0' }
            $G.S_txtVsResult.Text = ((T 'Timing the GPU denoise with {0} at once, about half a minute...') -f $n)
            Pump-Ui
            $s = Get-DenoiseSpeeds (Get-SettingsVspipe) $dev $n { param($done) Pump-Ui }
            if ($s.Count -eq 0) { $G.S_txtVsResult.Text = (T 'The denoise did not run. Check VapourSynth first.'); return }
            $parts = @()
            foreach ($x in $s) { $parts += ('{0}: {1} fps' -f (T $x[0]), $x[1].ToString('0.0', $inv)) }
            $G.S_txtVsResult.Text = (((T 'GPU {0}, {1} at once, blank 1080p, no encoding:') -f $dev, $n) + "`n" + ($parts -join "`n") + "`n" + (T 'The encode cannot be faster than the denoise; when the encode is slower, the CPU is the limit.'))
        })
    $G.S_btnPack.Add_Click({
            $G.S_txtPack.Text = (T 'Building the portable pack...')
            Pump-Ui
            $r = Build-PortablePack
            $G.S_txtPack.Text = Get-PackStatus $G.Here
            $G.S_txtVsResult.Text = ''
            Gui-Msg ("Portable pack:`n`n" + $r + "`n`nZip the whole program folder to take it to another PC.")
        })
    $G.S_btnSvtCheck.Add_Click({
            $eff = Get-EffectiveConfig $G.Here
            $cur = Get-SvtVersion $eff['SVT_EXE']
            try { $rel = Get-LatestSvt }
            catch { Gui-Msg ('Could not reach the SVT-AV1 releases page: ' + $_.Exception.Message); return }
            if ($cur -ne '' -and -not (Test-Newer $cur $rel.Version)) { Gui-Msg ('SVT-AV1 ' + $cur + ' is up to date [newest release ' + $rel.Version + ', ' + $rel.Date + '].'); return }
            $ans = Show-Ask 'SVT-AV1 update' ('You have SVT-AV1 ' + $cur + '. The newest release is ' + $rel.Version + ' [' + $rel.Date + '].' + "`n`nThe easiest way to update is Setup and updates > Build latest. Open the releases page instead?") @('Yes', 'No')
            if ($ans -eq 'Yes') { Start-Process $rel.Url }
        })
    $G.S_btnSvtInstall.Add_Click({
            $G.S_txtPack.Text = (T 'Testing the new SVT-AV1 build...')
            Pump-Ui
            $r = Install-SvtBuild
            $G.S_txtPack.Text = Get-PackStatus $G.Here
            Gui-Msg $r
        })
    $G.S_btnSvtBack.Add_Click({
            Gui-Msg (Restore-SvtBackup)
            $G.S_txtPack.Text = Get-PackStatus $G.Here
        })
    $G.S_btnCancel.Add_Click({ Build-SettingsPage; Fill-AppDefaults })
    $G.S_btnSave.Add_Click({
            $G.Raw = Get-Config $G.Here
            # paths taken over by the portable pack stay as they were in av1_config.ini [the fallback]
            if (-not $G.S_PackSvt) { $G.Raw['SVT_EXE'] = $G.S_tbSvt.Text.Trim() }
            if (-not $G.S_PackTables) { $G.Raw['DIR_TABLES'] = $G.S_tbTables.Text.Trim() }
            if (-not $G.S_PackVs) { $G.Raw['VSPIPE'] = $G.S_tbVs.Text.Trim() }
            $G.Raw['KNLM_DEVICE'] = [string][int](To-Num $G.S_tbDevice.Text)
            $G.Raw['PREF_LANG'] = $G.S_tbLang.Text.Trim().ToLower()
            $wait = [int](To-Num $G.S_tbWait.Text)
            if ($wait -lt 5) { $wait = 60 }
            $G.Raw['AUTO_WAIT'] = [string]$wait
            if ($null -ne $G.S_cbDefProfile.SelectedItem) { $G.Raw['DEFAULT_PROFILE'] = [string]$G.S_cbDefProfile.SelectedItem }
            if ($G.S_chkQuality.IsChecked) { $G.Raw['QUALITY'] = '1' } else { $G.Raw['QUALITY'] = '0' }
            if ($G.S_chkConsole.IsChecked) { $G.Raw['GUI_CONSOLE'] = '1' } else { $G.Raw['GUI_CONSOLE'] = '0' }
            $G.Raw['ENC_PARALLEL'] = $Choices.parallel.Values[[math]::Max(0, $G.S_cbParallel.SelectedIndex)]
            $G.Raw['HW_DECODE'] = $Choices.hw_decode.Values[[math]::Max(0, $G.S_cbHwDec.SelectedIndex)]
            $oldLook = [string]$G.Raw['UI_SCALE']
            if ($G.S_cbScale.SelectedIndex -le 0) { $G.Raw['UI_SCALE'] = 'auto' }
            else { $G.Raw['UI_SCALE'] = [string]$UiScales[$G.S_cbScale.SelectedIndex - 1] }
            $G.Raw['DEF_AUDIO_FORMAT'] = $Choices.audio_format.Values[[math]::Max(0, $G.S_cbDefAudFormat.SelectedIndex)]
            $G.Raw['DEF_AUDIO_CHANNELS'] = $Choices.audio_channels.Values[[math]::Max(0, $G.S_cbDefAudCh.SelectedIndex)]
            if ($G.S_chkDefAudNorm.IsChecked) { $G.Raw['DEF_AUDIO_NORM'] = '1' } else { $G.Raw['DEF_AUDIO_NORM'] = '0' }
            $G.Raw['DEF_AUDIO_LOUDNESS'] = $AudLouds[[math]::Max(0, $G.S_cbDefAudLoud.SelectedIndex)]
            $G.Raw['DEF_AUDIO_DIALOGUE'] = $AudDialogs[[math]::Max(0, $G.S_cbDefAudDialog.SelectedIndex)]
            $G.Raw['DEF_CROP'] = $Choices.crop.Values[[math]::Max(0, $G.S_cbDefCrop.SelectedIndex)]
            $od = $G.S_tbDefOutDir.Text.Trim().Trim('"')
            if ($od -ne '' -and ($od -notmatch '^([A-Za-z]:\\|\\\\)' -or $od -match '[*?"<>|%!]')) { Gui-Msg 'Default output folder: a full path like D:\AV1 or \\NAS\Films, or blank for next to the source.'; return }
            $G.Raw['DEF_OUT_DIR'] = $od
            $on = $G.S_tbDefOutName.Text.Trim()
            if (-not (Test-OutName $on)) { Gui-Msg 'Default file name: it cannot be empty or contain \ / : * ? " < > | % ! ^ &'; return }
            $G.Raw['DEF_OUT_NAME'] = $on
            $G.Raw['DEF_OUT_EXISTS'] = $Choices.out_exists.Values[[math]::Max(0, $G.S_cbDefOutExists.SelectedIndex)]
            $G.LookChanged = ($oldLook -ne [string]$G.Raw['UI_SCALE'])
            $oldLang = [string]$G.Raw['UI_LANG']
            if ($G.S_cbLang.SelectedIndex -ge 0) { $G.Raw['UI_LANG'] = [string]$G.Langs[$G.S_cbLang.SelectedIndex][0] }
            $G.LangChanged = ($oldLang -ne [string]$G.Raw['UI_LANG'])
            Save-Config $G.Here $G.Raw
            $G.Cfg = Get-EffectiveConfig $G.Here
            $script:PrefLang = $G.Cfg['PREF_LANG']
            $vs = Test-VapourSynth $G.Cfg['VSPIPE']
            $G.HasVs = $vs[0]
            $G.VsNote = $vs[1]
            foreach ($it in $G.Queue) { Normalize-Item $it }
            $G.lvQueue.Items.Refresh()
            Show-Details
            Complete-SettingsSave
        })
    $G.LookChanged = $false
    $G.LangChanged = $false
    # the page's content goes into the App settings tab [the main window does the UI scaling]
    $c = $w.Content
    $w.Content = $null
    if ($c -is [System.Windows.FrameworkElement]) { $c.LayoutTransform = [System.Windows.Media.Transform]::Identity }
    $G.bdAppSettings.Child = $c
}

function Complete-SettingsSave {
    $look = [bool]$G.LookChanged; $lang = [bool]$G.LangChanged
    Build-SettingsPage
    Fill-AppDefaults
    $G.txtNow.Text = (T 'Settings saved.')
    if ($look) { Set-ScaleMode ([string](Get-Config $G.Here)['UI_SCALE']) }
    if ($lang) {
        if ($G.Running) { Gui-Msg 'The new language applies the next time the window opens.' }
        elseif ((Show-Ask 'Language' 'The new language applies when the window opens again. Restart the window now? The queue comes back as it is.' @('Restart now', 'Later')) -eq 'Restart now') {
            Start-Process -FilePath (Join-Path $G.Here 'RazAV1.cmd') -WorkingDirectory $G.Here
            $G.Win.Close()
        }
    }
}

# ---- rc13: the file list beside every settings page, the app defaults on the pages, moving the window ----
$RailHosts = @{ tabVideo = 'bdRailVideo'; tabGrain = 'bdRailGrain'; tabAudio = 'bdRailAudio'; tabSubs = 'bdRailSubs'; tabOutput = 'bdRailOutput'; tabPgAdv = 'bdRailAdv' }

# One file list, moved to the page that shows; its selection is the queue's selection
function Move-Rail {
    $tab = $G.tabPages.SelectedItem
    if ($null -eq $tab) { return }
    $hn = $RailHosts[[string]$tab.Name]
    if ($null -eq $hn) { return }
    $dst = $G[$hn]
    if ($G.dpRail.Parent -eq $dst) { return }
    $old = $G.dpRail.Parent
    if ($null -ne $old) { $old.Child = $null }
    $dst.Child = $G.dpRail
}

function Update-RailText {
    $n = @($G.lvQueue.SelectedItems).Count
    if ($G.Queue.Count -eq 0) { $G.txtRail.Text = (T 'No files yet. Add them on the Files page.') }
    elseif ($n -eq 0) { $G.txtRail.Text = (T 'Pick a file to change its settings.') }
    else { $G.txtRail.Text = ((T 'Changing {0} of {1} files') -f $n, $G.Queue.Count) }
}

function Sync-RailFromQueue {
    if ($G.RailSync) { Update-RailText; return }
    $G.RailSync = $true
    try {
        $G.lbRail.SelectedItems.Clear()
        foreach ($x in @($G.lvQueue.SelectedItems)) { [void]$G.lbRail.SelectedItems.Add($x) }
    }
    catch { }
    finally { $G.RailSync = $false }
    Update-RailText
}

function Sync-QueueFromRail {
    if ($G.RailSync) { return }
    $G.RailSync = $true
    try {
        $G.lvQueue.SelectedItems.Clear()
        foreach ($x in @($G.lbRail.SelectedItems)) { [void]$G.lvQueue.SelectedItems.Add($x) }
    }
    catch { }
    finally { $G.RailSync = $false }
    Update-RailText
}

# The app defaults on the pages: each control and its av1_config.ini key. They are saved as soon as they
# change, and the App settings page reads the same keys, so both always show the same.
$AppDefs = @(
    @{ N = 'cbAppDefProfile'; K = 'DEFAULT_PROFILE'; T = 'profile' }
    @{ N = 'cbAppHwDec'; K = 'HW_DECODE'; T = 'combo'; C = 'hw_decode'; L = @('Auto  [where the test found it faster and lighter]', 'On  [wherever it works]', 'Off  [the CPU decodes]') }
    @{ N = 'cbAppParallel'; K = 'ENC_PARALLEL'; T = 'combo'; C = 'parallel'; L = @('auto', '1  [one encode, as before 1.2]', '2', '3', '4', '6', '8') }
    @{ N = 'cbAppDefCrop'; K = 'DEF_CROP'; T = 'combo'; C = 'crop'; L = @('Auto  [remove black bars]', 'Off') }
    @{ N = 'chkAppQuality'; K = 'QUALITY'; T = 'check'; On = '1'; Off = '0' }
    @{ N = 'tbAppDevice'; K = 'KNLM_DEVICE'; T = 'int' }
    @{ N = 'tbAppLang'; K = 'PREF_LANG'; T = 'lang' }
    @{ N = 'cbAppAudFormat'; K = 'DEF_AUDIO_FORMAT'; T = 'combo'; C = 'audio_format'; L = @('Opus', 'Keep the original') }
    @{ N = 'cbAppAudCh'; K = 'DEF_AUDIO_CHANNELS'; T = 'combo'; C = 'audio_channels'; L = @('Auto  [7.1 becomes 5.1]', 'Keep the channels', 'Stereo') }
    @{ N = 'chkAppAudNorm'; K = 'DEF_AUDIO_NORM'; T = 'check'; On = '1'; Off = '0' }
    @{ N = 'cbAppAudLoud'; K = 'DEF_AUDIO_LOUDNESS'; T = 'list'; V = $AudLouds; L = $AudLoudNames }
    @{ N = 'cbAppAudDialog'; K = 'DEF_AUDIO_DIALOGUE'; T = 'list'; V = $AudDialogs; L = $AudDialogNames }
    @{ N = 'chkAppAiOcr'; K = 'OCR_AI'; T = 'check'; On = 'auto'; Off = 'off' }
    @{ N = 'chkAppTess'; K = 'OCR_TESS'; T = 'check'; On = 'auto'; Off = 'off' }
    @{ N = 'chkAppAiHeavy'; K = 'OCR_HEAVY'; T = 'check'; On = 'auto'; Off = 'off' }
    @{ N = 'tbAppOutDir'; K = 'DEF_OUT_DIR'; T = 'dir' }
    @{ N = 'tbAppOutName'; K = 'DEF_OUT_NAME'; T = 'name' }
    @{ N = 'cbAppOutExists'; K = 'DEF_OUT_EXISTS'; T = 'combo'; C = 'out_exists'; L = @('Add a number', 'Skip the file', 'Replace it') }
)

function Get-AppDef([string]$name) {
    foreach ($d in $AppDefs) { if ($d.N -eq $name) { return $d } }
    return $null
}

function Get-AppDefValues($d) {
    if ($d.T -eq 'combo') { return @($Choices[$d.C].Values) }
    if ($d.T -eq 'list') { return @($d.V) }
    if ($d.T -eq 'profile') { return @($G.Profiles | ForEach-Object { [string]$_['name'] }) }
    return @()
}

function Init-AppDefaults {
    foreach ($d in $AppDefs) {
        $c = $G[$d.N]
        if ($d.T -eq 'profile') { foreach ($p in $G.Profiles) { [void]$c.Items.Add([string]$p['name']) } }
        elseif ($d.T -eq 'combo' -or $d.T -eq 'list') {
            foreach ($l in $d.L) {
                if ($l -eq 'auto') { [void]$c.Items.Add(((T 'Auto  [{0} on this PC]') -f (Get-ParallelWorkers 'auto' 'max'))) }
                else { [void]$c.Items.Add((T $l)) }
            }
        }
        if ($c -is [System.Windows.Controls.ComboBox]) {
            $c.Add_SelectionChanged({ param($sd, $e)
                    if ($G.AppDefLoading -or $sd.SelectedIndex -lt 0) { return }
                    $dd = Get-AppDef ([string]$sd.Name)
                    $vals = Get-AppDefValues $dd
                    if ($sd.SelectedIndex -lt $vals.Count) { Save-AppDefault $dd.K ([string]$vals[$sd.SelectedIndex]) }
                })
        }
        elseif ($c -is [System.Windows.Controls.CheckBox]) {
            $c.Add_Click({ param($sd, $e)
                    $dd = Get-AppDef ([string]$sd.Name)
                    if ([bool]$sd.IsChecked) { Save-AppDefault $dd.K $dd.On } else { Save-AppDefault $dd.K $dd.Off }
                })
        }
        elseif ($c -is [System.Windows.Controls.TextBox]) {
            $c.Add_LostFocus({ param($sd, $e)
                    if ($G.AppDefLoading) { return }
                    $dd = Get-AppDef ([string]$sd.Name)
                    $v = $sd.Text.Trim()
                    if ($dd.T -eq 'int') { $v = [string][int](To-Num $v) }
                    elseif ($dd.T -eq 'lang') { $v = $v.ToLower() }
                    elseif ($dd.T -eq 'dir') {
                        $v = $v.Trim('"')
                        if ($v -ne '' -and ($v -notmatch '^([A-Za-z]:\\|\\\\)' -or $v -match '[*?"<>|%!]')) { Gui-Msg 'Default output folder: a full path like D:\AV1 or \\NAS\Films, or blank for next to the source.'; Fill-AppDefaults; return }
                    }
                    elseif ($dd.T -eq 'name') {
                        if (-not (Test-OutName $v)) { Gui-Msg 'Default file name: it cannot be empty or contain \ / : * ? " < > | % ! ^ &'; Fill-AppDefaults; return }
                    }
                    if ($v -ne [string](Get-Config $G.Here)[$dd.K]) { Save-AppDefault $dd.K $v }
                })
        }
    }
    $G.btnAppSetup.Add_Click({ Show-Setup; Fill-AppDefaults })
    Fill-AppDefaults
}

# Every app default control from av1_config.ini [after a change here, on App settings or in Setup]
function Fill-AppDefaults {
    $G.AppDefLoading = $true
    try {
        $raw = Get-Config $G.Here
        foreach ($d in $AppDefs) {
            $c = $G[$d.N]
            $v = [string]$raw[$d.K]
            switch ($d.T) {
                'profile' { $c.SelectedItem = [string]$G.Cfg['DEFAULT_PROFILE']; if ($c.SelectedIndex -lt 0 -and $c.Items.Count -gt 0) { $c.SelectedIndex = 0 } }
                'combo' { $c.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$Choices[$d.C].Values, (Get-Choice $d.C $v))) }
                'list' { $c.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]$d.V, $v)) }
                'check' { $c.IsChecked = ($v -ne $d.Off) }
                default { $c.Text = $v }
            }
        }
        $G.txtAppAiOcr.Text = Get-OcrReadersText
    }
    finally { $G.AppDefLoading = $false }
}

function Save-AppDefault([string]$key, [string]$value) {
    Set-ConfigValue $key $value
    $G.Cfg = Get-EffectiveConfig $G.Here
    if ($key -eq 'PREF_LANG') { $script:PrefLang = $G.Cfg['PREF_LANG'] }
    foreach ($it in $G.Queue) { Normalize-Item $it }
    $G.lvQueue.Items.Refresh()
    $G.txtNow.Text = (T 'Saved for every file:') + ' ' + $key.ToLower().Replace('_', ' ')
}

# The window moves when it is dragged from any empty spot [not from buttons, lists, boxes or tabs]
function Test-DragSpot($src) {
    $o = $src
    if ($o -isnot [System.Windows.Media.Visual] -and $o -isnot [System.Windows.Media.Media3D.Visual3D]) { return $false }
    while ($null -ne $o) {
        if ($o -is [System.Windows.Controls.Primitives.ButtonBase] -or $o -is [System.Windows.Controls.Primitives.TextBoxBase] -or
            $o -is [System.Windows.Controls.ComboBox] -or $o -is [System.Windows.Controls.ListBox] -or
            $o -is [System.Windows.Controls.DataGrid] -or $o -is [System.Windows.Controls.TreeView] -or ($null -ne $G.bdStrip -and $o -eq $G.bdStrip) -or
            $o -is [System.Windows.Controls.Primitives.ScrollBar] -or $o -is [System.Windows.Controls.Primitives.Thumb] -or
            $o -is [System.Windows.Controls.Slider] -or $o -is [System.Windows.Controls.TabItem] -or
            $o -is [System.Windows.Controls.ListViewItem] -or $o -is [System.Windows.Controls.ListBoxItem] -or
            $o -is [System.Windows.Controls.Primitives.DataGridColumnHeader] -or $o -is [System.Windows.Controls.GridSplitter] -or
            $o -is [System.Windows.Controls.PasswordBox] -or $o -is [System.Windows.Controls.ProgressBar] -or
            $o -is [System.Windows.Documents.Hyperlink]) { return $false }
        if ($o -is [System.Windows.Window]) { return $true }
        if ($o -is [System.Windows.Media.Visual] -or $o -is [System.Windows.Media.Media3D.Visual3D]) { $o = [System.Windows.Media.VisualTreeHelper]::GetParent($o) }
        else { return $false }
    }
    return $false
}

$UiScales = @(80, 90, 100, 110, 125, 150)

# UI size: 'auto' follows the window [everything shrinks or grows with it], or a fixed percentage.
# Applied straight away, no restart. Other windows open at the size the main window has at that moment.
function Set-ScaleMode([string]$v) {
    if ($v -eq 'auto') { $script:UiScaleMode = 'auto' }
    else {
        $script:UiScaleMode = 'fixed'
        $z = [int](To-Num $v)
        if ($UiScales -contains $z) { $script:UiScale = $z / 100.0 } else { $script:UiScale = 1.0 }
    }
    if ($null -ne $G.Win) {
        $G.AppliedScale = 0
        Update-MainScale
    }
}

function Update-MainScale {
    if ($null -eq $G.Win -or $G.Win.Content -isnot [System.Windows.FrameworkElement]) { return }
    $sc = [double]$script:UiScale
    if ($script:UiScaleMode -eq 'auto') {
        $w = $G.Win.ActualWidth; $h = $G.Win.ActualHeight
        if ($w -le 0 -or $h -le 0) { return }
        $sc = [math]::Min($w / 1300.0, $h / 820.0)
        $sc = [math]::Max(0.7, [math]::Min(1.5, $sc))
        $sc = [math]::Round($sc * 40) / 40
        $script:UiScale = $sc
        $G.Win.MinWidth = 860
        $G.Win.MinHeight = 600
    }
    else {
        $G.Win.MinWidth = [math]::Min([System.Windows.SystemParameters]::WorkArea.Width, 960 * $sc)
        $G.Win.MinHeight = [math]::Min([System.Windows.SystemParameters]::WorkArea.Height, 640 * $sc)
    }
    if ([math]::Abs($sc - [double]$G.AppliedScale) -lt 0.001) { return }
    $G.AppliedScale = $sc
    if ([math]::Abs($sc - 1.0) -lt 0.001) { $G.Win.Content.LayoutTransform = [System.Windows.Media.Transform]::Identity }
    else { $G.Win.Content.LayoutTransform = New-Object System.Windows.Media.ScaleTransform($sc, $sc) }
    # rc13: pixel rounding under a scaled layout rounds heights down and cuts the bottom line off buttons
    $G.Win.UseLayoutRounding = ([math]::Abs($sc - 1.0) -lt 0.001)
}

# Window size, settings panel width and bottom area height, remembered between sessions
# Window layout. UI_LAYOUT = "width,height,maximized,settings width" [older layouts with more values still read].
# UI_COLS = queue column widths.
function Restore-Layout {
    $l = ([string](Get-Config $G.Here)['UI_LAYOUT']).Split(',')
    if ($l.Count -ge 4) {
        $wa = [System.Windows.SystemParameters]::WorkArea
        $w = To-Num $l[0]; $h = To-Num $l[1]
        if ($w -ge 700 -and $w -le $wa.Width + 40) { $G.Win.Width = $w }
        if ($h -ge 500 -and $h -le $wa.Height + 40) { $G.Win.Height = $h }
        if ($l[2] -eq '1') { $G.Win.WindowState = 'Maximized' }
        $dw = To-Num $l[3]
        # [the 4th value was the settings panel width before rc13; the settings have their own pages now]
    }
    $cols = ([string](Get-Config $G.Here)['UI_COLS']).Split(',')
    $gv = $G.Win.FindName('lvQueue').View
    if ($cols.Count -eq $gv.Columns.Count) {
        for ($i = 0; $i -lt $cols.Count; $i++) {
            $cw = To-Num $cols[$i]
            if ($cw -ge 20 -and $cw -le 1500) { $gv.Columns[$i].Width = $cw }
        }
    }
}

function Save-Layout {
    try {
        $max = '0'
        $w = $G.Win.ActualWidth; $h = $G.Win.ActualHeight
        if ($G.Win.WindowState -eq 'Maximized') { $max = '1'; $w = $G.Win.RestoreBounds.Width; $h = $G.Win.RestoreBounds.Height }
        $dw = 400
        Set-ConfigValue 'UI_LAYOUT' (('{0},{1},{2},{3}' -f [math]::Round($w), [math]::Round($h), $max, [math]::Round($dw)))
        $cw = @($G.lvQueue.View.Columns | ForEach-Object { [math]::Round($_.ActualWidth) })
        Set-ConfigValue 'UI_COLS' ($cw -join ',')
    }
    catch { }
}

# Files page or Encoding page
function Show-Page([string]$which) {
    if ($which -eq 'encoding') { $G.tabPages.SelectedItem = $G.tabEncoding } else { $G.tabPages.SelectedItem = $G.tabFiles }
}

function Start-Gui {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
    $script:G = @{}
    $G.Here = $AppRoot
    $G.Cfg = Get-EffectiveConfig $G.Here
    $raw0 = Get-Config $G.Here
    $script:UiTheme = 'graphite'
    Load-Language ([string]$raw0['UI_LANG'])
    $script:UiScaleMode = 'fixed'
    if ([string]$raw0['UI_SCALE'] -eq 'auto') { $script:UiScaleMode = 'auto'; $script:UiScale = 1.0 }
    else {
        $z = [int](To-Num $raw0['UI_SCALE'])
        if ($UiScales -contains $z) { $script:UiScale = $z / 100.0 }
    }
    $G.UpdateNote = ''
    $script:PrefLang = $G.Cfg['PREF_LANG']
    $G.Profiles = Get-Profiles $G.Here
    $vs = Test-VapourSynth $G.Cfg['VSPIPE']
    $G.HasVs = $vs[0]
    $G.VsNote = $vs[1]
    $G.Loading = $false
    $G.Running = $false
    $G.CurIndex = 0
    $G.Engine = $null
    $G.Proc = $null
    $G.JobDir = $null
    $G.JobItems = @()
    $G.Analyse = $false
    $G.Aborted = $false
    $G.DoneAt = $null
    $G.LogChars = 0
    $G.Tick = 0
    $G.StatsDirty = $false
    $G.StDur = 0.0
    $G.StFps = 0.0
    $G.StAudio = 0.0
    $G.StEstimate = ''
    $G.Enc = $null

    $script:AppIcon = New-AppIcon
    $G.Win = Load-Xaml $GuiXaml
    $G.AppliedScale = $script:UiScale
    Restore-Layout
    $G.Win.Add_SizeChanged({ if ($script:UiScaleMode -eq 'auto') { Update-MainScale } })
    $G.Win.Add_Loaded({ Update-MainScale })
    $G.Win.Add_Closed({ Save-Layout; Save-Queue })
    $script:GuiPump = $true
    try {
        Ensure-Bg
        New-Item -ItemType Directory -Force -Path (Join-Path $G.Here 'logs') | Out-Null
        [Av1Bg]::InstallCrashLog((Join-Path $G.Here 'logs\crash.log'))
    }
    catch { }
    # An error inside a button or list handler shows a message instead of closing the window
    $G.Win.Dispatcher.Add_UnhandledException({
            param($s, $e)
            $e.Handled = $true
            Write-LogFile 'errors.log' ($e.Exception.ToString())
            try { Gui-Msg ('Something went wrong: ' + $e.Exception.Message + "`n`nThe window stays open. If this repeats, send a screenshot of this message.") } catch { }
        })
    foreach ($n in @('btnSetup', 'btnSettings', 'txtSub', 'spQueueTools', 'btnAddFiles', 'btnAddFolder', 'btnRemove', 'btnClear', 'btnSelectAll', 'lvQueue', 'txtEmpty',
            'spPlanTools', 'btnAnalyse', 'btnPlan', 'txtPlan',
            'txtSource', 'txtNote', 'cbProfile', 'txtProfile', 'cbWorkflow', 'cbMode', 'cbGrain', 'cbDenoiser', 'txtDnNote', 'tbCrf', 'cbAudio', 'cbAud2Mode', 'cbAudio2', 'lbSubs',
            'cbEncoder', 'txtEncoder', 'cbCrop', 'tbPreset', 'tbKeyint', 'tbSvtParams', 'txtParams',
            'cbResize', 'tbTune', 'tbVboost', 'tbFilmGrain', 'btnSaveProfile', 'cbGrainIso', 'cbGrainStr', 'chkSceneKf', 'cbSceneCrf',
            'tabDetails', 'tabVideo', 'tabGrain', 'tabAudio', 'tabSubs', 'tabAdv', 'btnResetVideo', 'btnResetGrain', 'btnResetAdv',
            'spKnlm', 'chkKnlmAuto', 'chkProtect', 'chkSkin', 'chkLowLight', 'cbGrainShape', 'cbGrainColor', 'cbKnlmRemove', 'cbKnlmAdapt', 'cbKnlmScale', 'cbKnlmD', 'cbKnlmA', 'chkDarkTune',
            'btnSubToggle', 'btnSubUp', 'btnSubDown', 'btnSubAdd', 'btnSubConvert', 'btnSubRefresh', 'cbSubDefault', 'cbSubOcr', 'btnSubOcrTest', 'btnSubOcrNow', 'chkSubOcrLearn', 'chkSubOcrFixes', 'btnSubOcrHist', 'chkSubOcrWords', 'btnSubWords', 'chkSubOcrInk',
            'tabOutput', 'tabSource', 'tabCommand', 'cbOutWhere', 'dpOutDir', 'btnOutBrowse', 'tbOutDir', 'tbOutName', 'txtOutPreview', 'cbOutExists',
            'btnResetOutput', 'tbSrcInfo', 'btnCopyCmd', 'tbCmd', 'cbCrfPick', 'cbAudFormat', 'spAudOpus', 'cbAudChannels', 'tbAudKbps', 'chkAudNorm', 'cbAudLoud', 'cbAudDialog', 'txtAudNote', 'btnResetAudio', 'txtProfileSum',
            'txtWarn', 'cbSimpleQ', 'tabPages', 'tabFiles', 'tabEncoding', 'bdStrip', 'txtStrip', 'txtStripPct', 'pbStrip', 'hdrFiles', 'hdrEncoding', 'btnSimple', 'btnHistory', 'btnAbout', 'btnUp', 'btnDown', 'btnOpenOut', 'btnPlayOut', 'btnDiag',
            'btnPause', 'btnStop', 'btnAbort', 'btnStart', 'wpGlobal', 'cbCpu', 'cbDone', 'chkApprove', 'txtNow', 'txtPct', 'txtStage', 'pb', 'wpStats',
            'stSize', 'stSizeSub', 'stEta', 'stEtaSub', 'stSpeed', 'stSpeedSub', 'stRate', 'stRateSub', 'stFrames', 'stFramesSub',
            'txtEstimate', 'txtQuality', 'btnReel', 'btnApprove', 'btnHold', 'btnSkip', 'dpDone', 'txtDone', 'btnDoneCancel',
            'chkFollow', 'btnCopyLog', 'btnClearLog', 'btnLogs', 'tbLog', 'txtLive', 'txtLive2', 'txtLive3', 'gridLive',
            'pgVideoBody', 'pgGrainBody', 'pgAudioBody', 'pgSubsBody', 'pgOutputBody', 'pgAdvBody', 'tabPgAdv', 'tabApp', 'bdAppSettings',
            'bdRailVideo', 'bdRailGrain', 'bdRailAudio', 'bdRailSubs', 'bdRailOutput', 'bdRailAdv', 'dpRail', 'lbRail', 'txtRail',
            'cbAppDefProfile', 'cbAppHwDec', 'cbAppParallel', 'cbAppDefCrop', 'chkAppQuality', 'tbAppDevice', 'tbAppLang', 'cbAppAudFormat',
            'cbAppAudCh', 'chkAppAudNorm', 'cbAppAudLoud', 'cbAppAudDialog', 'chkAppAiOcr', 'chkAppTess', 'chkAppAiHeavy', 'txtAppAiOcr', 'btnAppSetup', 'tbSubOcrLog', 'tbAppOutDir',
            'tbAppOutName', 'cbAppOutExists')) {
        $G[$n] = $G.Win.FindName($n)
        if ($null -eq $G[$n]) { throw ('The window layout has no element named ' + $n) }
    }
    $G.Queue = New-Object System.Collections.ObjectModel.ObservableCollection[object]
    $G.lvQueue.ItemsSource = $G.Queue
    $G.lbRail.ItemsSource = $G.Queue
    $G.RailSync = $false
    Init-AppDefaults

    foreach ($p in $G.Profiles) { [void]$G.cbProfile.Items.Add($p['name']) }
    foreach ($w in $WfNames) { [void]$G.cbWorkflow.Items.Add((T $w)) }
    [void]$G.cbMode.Items.Add((T 'Static  [one strength for the whole film]'))
    [void]$G.cbMode.Items.Add((T 'Adaptive  [per-scene strength from the grain plan]'))
    [void]$G.cbDenoiser.Items.Add((T 'KNLMeansCL  [GPU, VapourSynth]'))
    [void]$G.cbDenoiser.Items.Add((T 'None'))
    [void]$G.cbGrainStr.Items.Add((T 'Less  [80% of the removed grain]'))
    [void]$G.cbGrainStr.Items.Add((T 'All of it  [100%, RAZ Triangle]'))
    [void]$G.cbGrainStr.Items.Add((T 'More  [120%]'))
    [void]$G.cbGrainStr.Items.Add((T 'Much more  [150%]'))
    [void]$G.cbGrainShape.Items.Add((T 'Like the film  [measured, RAZ Triangle]'))
    [void]$G.cbGrainShape.Items.Add((T 'Fine  [single-pixel grain, as in 1.1]'))
    [void]$G.cbGrainShape.Items.Add((T 'Medium clumps'))
    [void]$G.cbGrainShape.Items.Add((T 'Coarse clumps  [16mm, old film]'))
    [void]$G.cbGrainColor.Items.Add((T 'Like the film  [measured]'))
    [void]$G.cbGrainColor.Items.Add((T 'Off  [brightness grain only]'))
    [void]$G.cbSubOcr.Items.Add((T 'Read to text [OCR], pictures dropped'))
    [void]$G.cbSubOcr.Items.Add((T 'Read to text [OCR], pictures kept too'))
    [void]$G.cbSubOcr.Items.Add((T 'Keep the pictures as they are'))
    [void]$G.cbCrop.Items.Add((T 'Auto  [scans the whole film, keeps every aspect ratio]'))
    [void]$G.cbCrop.Items.Add((T 'Off  [keep the full frame]'))
    [void]$G.cbResize.Items.Add((T 'As the workflow sets it'))
    [void]$G.cbResize.Items.Add((T '1080p  [scale down to 1920 wide]'))
    [void]$G.cbResize.Items.Add((T '720p  [scale down to 1280 wide]'))
    [void]$G.cbSimpleQ.Items.Add((T 'Smaller  [saves the most space]'))
    [void]$G.cbSimpleQ.Items.Add((T 'Balanced'))
    [void]$G.cbSimpleQ.Items.Add((T 'Better  [more detail, bigger files]'))
    [void]$G.cbGrainIso.Items.Add((T 'Auto  [from the grain choice]'))
    foreach ($v in $IsoLadder) { [void]$G.cbGrainIso.Items.Add('ISO ' + $v) }
    foreach ($t in @('Next to the source', 'This folder')) { [void]$G.cbOutWhere.Items.Add((T $t)) }
    foreach ($t in @('Add a number  [Film (2).mkv]', 'Skip the file', 'Replace it')) { [void]$G.cbOutExists.Items.Add((T $t)) }
    [void]$G.cbAudFormat.Items.Add((T 'Opus  [small, sounds the same]'))
    [void]$G.cbAudFormat.Items.Add((T 'Keep the original  [copy, e.g. TrueHD Atmos; much bigger]'))
    [void]$G.cbAudChannels.Items.Add((T 'Auto  [7.1 and 6.1 become 5.1; a 5.1 with almost silent surrounds becomes stereo]'))
    [void]$G.cbAudChannels.Items.Add((T 'Keep the channels  [7.1 stays 7.1]'))
    [void]$G.cbAudChannels.Items.Add((T 'Stereo  [for TV speakers and headphones]'))
    foreach ($t in $AudLoudNames) { [void]$G.cbAudLoud.Items.Add((T $t)) }
    foreach ($t in $AudDialogNames) { [void]$G.cbAudDialog.Items.Add((T $t)) }
    foreach ($t in $AudSecondNames) { [void]$G.cbAud2Mode.Items.Add((T $t)) }
    foreach ($t in $SceneCrfNames) { [void]$G.cbSceneCrf.Items.Add((T $t)) }
    foreach ($v in $KnlmScales) {
        $lbl = 'x' + ([double]$v).ToString('0.0#', $inv)
        if ($v -eq 1.0) { $lbl += '  ' + (T '[as measured]') } elseif ($v -lt 1.0) { $lbl += '  ' + (T '[gentler, keeps more grain]') } else { $lbl += '  ' + (T '[stronger, smaller files]') }
        [void]$G.cbKnlmScale.Items.Add($lbl)
    }
    [void]$G.cbKnlmRemove.Items.Add((T '60%  [keeps the most real texture, biggest]'))
    [void]$G.cbKnlmRemove.Items.Add((T '70%  [more real texture, a bit bigger]'))
    [void]$G.cbKnlmRemove.Items.Add((T '80%  [RAZ Triangle]'))
    [void]$G.cbKnlmRemove.Items.Add((T '90%  [smoother, smaller]'))
    [void]$G.cbKnlmRemove.Items.Add((T '95%  [very smooth, for very grainy films]'))
    [void]$G.cbKnlmRemove.Items.Add((T '100%  [strongest, can look waxy]'))
    [void]$G.cbKnlmAdapt.Items.Add((T 'Off  [the same share for every scene]'))
    [void]$G.cbKnlmAdapt.Items.Add((T '+/- 5 points'))
    [void]$G.cbKnlmAdapt.Items.Add((T '+/- 10 points  [RAZ Triangle]'))
    [void]$G.cbKnlmD.Items.Add((T '0  [this frame only, weakest]'))
    [void]$G.cbKnlmD.Items.Add((T '1  [one each side, RAZ Triangle]'))
    [void]$G.cbKnlmD.Items.Add((T '2  [two each side, cleaner]'))
    [void]$G.cbKnlmD.Items.Add((T '3  [three each side, most GPU]'))
    [void]$G.cbKnlmA.Items.Add((T '1  [small, least GPU]'))
    [void]$G.cbKnlmA.Items.Add((T '2  [RAZ Triangle]'))
    [void]$G.cbKnlmA.Items.Add((T '3  [wider]'))
    [void]$G.cbKnlmA.Items.Add((T '4  [widest, most GPU]'))
    $G.Simple = ([string](Get-Config $G.Here)['UI_SIMPLE'] -eq '1')
    $G.TotalSaved = Get-TotalSaved
    $G.RunSaved = 0.0
    $G.LastOut = ''
    Apply-ViewMode
    Fill-Encoders
    foreach ($c in $CpuNames) { [void]$G.cbCpu.Items.Add((T $c)) }
    foreach ($d in $DoneNames) { [void]$G.cbDone.Items.Add((T $d)) }
    $G.cbCpu.SelectedIndex = 0
    $G.cbDone.SelectedIndex = 0
    Set-DetailsEnabled $false
    $G.btnPlan.IsEnabled = $false
    Update-Empty

    $G.Win.Add_DragOver({ param($s, $e) $e.Effects = [System.Windows.DragDropEffects]::Copy; $e.Handled = $true })
    $G.Win.Add_Drop({
            param($s, $e)
            if ($G.Running) { return }
            $paths = $e.Data.GetData([System.Windows.DataFormats]::FileDrop)
            if ($null -ne $paths) { Add-Paths ([string[]]$paths) }
        })
    $G.btnAddFiles.Add_Click({
            $d = New-Object Microsoft.Win32.OpenFileDialog
            $d.Multiselect = $true
            $d.Filter = 'Video|*.mkv;*.mp4;*.m4v;*.m2ts;*.ts;*.mov;*.avi;*.webm|All files|*.*'
            if ($d.ShowDialog() -eq $true) { Add-Paths $d.FileNames }
        })
    $G.btnAddFolder.Add_Click({
            $d = New-Object System.Windows.Forms.FolderBrowserDialog
            if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Add-Paths @($d.SelectedPath) }
        })
    $G.btnRemove.Add_Click({
            foreach ($it in @($G.lvQueue.SelectedItems)) { [void]$G.Queue.Remove($it) }
            Update-Empty
        })
    $G.btnClear.Add_Click({ $G.Queue.Clear(); Update-Empty })
    $G.btnSelectAll.Add_Click({ $G.lvQueue.SelectAll() })

    # Keyboard: each shortcut does what its button does, and only when that button is usable right now
    $G.Win.Add_PreviewKeyDown({
            param($s, $e)
            $K = [System.Windows.Input.Key]
            $mods = [System.Windows.Input.Keyboard]::Modifiers
            $ctrl = (($mods -band [System.Windows.Input.ModifierKeys]::Control) -ne 0)
            $shift = (($mods -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0)
            $key = $e.Key
            if ($key -eq $K::System) { $key = $e.SystemKey }    # Alt+key arrives as Key.System
            $alt = (($mods -band [System.Windows.Input.ModifierKeys]::Alt) -ne 0)
            $click = {
                param($b)
                if ($null -ne $b -and $b.IsEnabled -and $b.IsVisible) { $b.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
            }
            $inQueue = $G.lvQueue.IsKeyboardFocusWithin
            if ($key -eq $K::Delete -and $inQueue -and -not $ctrl -and -not $alt) { & $click $G.btnRemove; $e.Handled = $true; return }
            if ($alt -and $inQueue -and $key -eq $K::Up) { & $click $G.btnUp; $e.Handled = $true; return }
            if ($alt -and $inQueue -and $key -eq $K::Down) { & $click $G.btnDown; $e.Handled = $true; return }
            if ($ctrl -and $key -eq $K::O) {
                if ($shift) { & $click $G.btnAddFolder } else { & $click $G.btnAddFiles }
                $e.Handled = $true; return
            }
            if ($ctrl -and ($key -eq $K::D1 -or $key -eq $K::NumPad1)) { Show-Page 'files'; $e.Handled = $true; return }
            if ($ctrl -and ($key -eq $K::D2 -or $key -eq $K::NumPad2)) { Show-Page 'encoding'; $e.Handled = $true; return }
        })
    $G.lvQueue.Add_SelectionChanged({ Show-Details; Sync-RailFromQueue })
    $G.lbRail.Add_SelectionChanged({ Sync-QueueFromRail })
    $G.Queue.Add_CollectionChanged({ Update-RailText })
    # rc13: page tabs: the file list moves along, App settings is built when it opens, Advanced fills its views
    $G.tabPages.Add_SelectionChanged({
            param($sd, $e)
            if ($e.OriginalSource -ne $G.tabPages) { return }
            Move-Rail
            Update-RailText
            $tab = $G.tabPages.SelectedItem
            if ($tab -eq $G.tabApp) { Build-SettingsPage }
            elseif ($null -ne $tab -and $null -ne $RailHosts[[string]$tab.Name]) {
                Fill-AppDefaults
                if ($tab -eq $G.tabPgAdv) { $first = @($G.lvQueue.SelectedItems); if ($first.Count -gt 0) { Fill-LazyTab $first[0] } }
            }
        })
    $G.Win.Add_PreviewMouseLeftButtonDown({
            param($sd, $e)
            if ($e.ClickCount -ne 1 -or $e.ButtonState -ne 'Pressed') { return }
            if ($G.Win.WindowState -ne 'Normal') { return }
            if (Test-DragSpot $e.OriginalSource) { try { $G.Win.DragMove() } catch { } }
        })

    $G.cbProfile.Add_SelectionChanged({
            if ($G.Loading -or $null -eq $G.cbProfile.SelectedItem) { return }
            $p = Get-ProfileByName ([string]$G.cbProfile.SelectedItem)
            Edit-Selected { param($it) Apply-ProfileToItem $it $p }
        })
    $G.cbWorkflow.Add_SelectionChanged({
            if ($G.Loading -or $G.cbWorkflow.SelectedIndex -lt 0) { return }
            $wf = $G.cbWorkflow.SelectedIndex + 1
            Edit-Selected {
                param($it)
                $p = Get-ProfileByName $it.Profile
                $wasDefault = ($it.Crf -eq (Get-ProfileCrf $p $it.Workflow))
                $presetDefault = ([string]$it.Preset -eq (Get-ProfilePreset $p $it.Workflow))
                $it.Workflow = $wf
                if ($wasDefault) { $it.Crf = Get-ProfileCrf $p $wf }
                if ($presetDefault) { $it.Preset = Get-ProfilePreset $p $wf }
            }
        })
    $G.cbMode.Add_SelectionChanged({
            if ($G.Loading -or $G.cbMode.SelectedIndex -lt 0) { return }
            $m = $G.cbMode.SelectedIndex + 1
            Edit-Selected { param($it) $it.Mode = $m }
        })
    $G.cbGrain.Add_SelectionChanged({
            if ($G.Loading -or $G.cbGrain.SelectedIndex -lt 0) { return }
            $gi = $G.cbGrain.SelectedIndex
            Edit-Selected { param($it) if ($it.Mode -eq 2) { $it.Grain = $gi + 2 } else { $it.Grain = $gi + 1 } }
        })
    $G.cbDenoiser.Add_SelectionChanged({
            if ($G.Loading -or $G.cbDenoiser.SelectedIndex -lt 0) { return }
            $dn = $Choices.denoiser.Values[$G.cbDenoiser.SelectedIndex]
            Edit-Selected { param($it) $it.Denoiser = $dn }
        })
    $G.cbEncoder.Add_SelectionChanged({
            if ($G.Loading -or $G.cbEncoder.SelectedIndex -lt 0) { return }
            $id = @($EncoderDefs.Keys)[$G.cbEncoder.SelectedIndex]
            Edit-Selected { param($it) $it.Encoder = $id }
        })
    $G.cbCrop.Add_SelectionChanged({
            if ($G.Loading -or $G.cbCrop.SelectedIndex -lt 0) { return }
            $c = $Choices.crop.Values[$G.cbCrop.SelectedIndex]
            Edit-Selected { param($it) $it.Crop = $c }
        })
    $G.tbPreset.Add_TextChanged({
            if ($G.Loading) { return }
            $t = $G.tbPreset.Text.Trim()
            $v = 0
            if ($t -eq '' -or ([int]::TryParse($t, [ref]$v) -and $v -ge -3 -and $v -le 13)) {
                foreach ($it in @($G.lvQueue.SelectedItems)) { $it.Preset = $t }
            }
        })
    $G.cbResize.Add_SelectionChanged({
            if ($G.Loading -or $G.cbResize.SelectedIndex -lt 0) { return }
            $r = @('', '1920', '1280')[$G.cbResize.SelectedIndex]
            Edit-Selected { param($it) $it.Resize = $r }
        })
    # small number fields: blank or a whole number in range, otherwise the value is not taken
    foreach ($fld in @(@('tbTune', 'Tune', 0, 9), @('tbVboost', 'VBoost', 0, 4), @('tbFilmGrain', 'FilmGrain', 0, 50))) {
        $box = $G[$fld[0]]
        $box.Tag = $fld
        $box.Add_TextChanged({
                param($s, $e)
                if ($G.Loading) { return }
                $f2 = $s.Tag
                $t = $s.Text.Trim()
                $v = 0
                if ($t -eq '' -or ([int]::TryParse($t, [ref]$v) -and $v -ge [int]$f2[2] -and $v -le [int]$f2[3])) {
                    foreach ($it in @($G.lvQueue.SelectedItems)) { $it.($f2[1]) = $t }
                }
            })
    }
    $G.btnSaveProfile.Add_Click({ Save-ItemAsProfile })
    $G.cbGrainStr.Add_SelectionChanged({
            if ($G.Loading -or $G.cbGrainStr.SelectedIndex -lt 0) { return }
            $v = [string]$GrainStrengths[$G.cbGrainStr.SelectedIndex]
            Edit-Selected { param($it) $it.GrainStr = $v }
        })
    $G.cbGrainIso.Add_SelectionChanged({
            if ($G.Loading -or $G.cbGrainIso.SelectedIndex -lt 0) { return }
            $v = ''
            if ($G.cbGrainIso.SelectedIndex -gt 0) { $v = [string]$IsoLadder[$G.cbGrainIso.SelectedIndex - 1] }
            Edit-Selected { param($it) $it.GrainIso = $v }
        })
    $G.chkDarkTune.Add_Click({
            if ($G.Loading) { return }
            $v = '0'
            if ($G.chkDarkTune.IsChecked) { $v = '1' }
            Edit-Selected { param($it) $it.DarkTune = $v }
        })
    $G.cbKnlmRemove.Add_SelectionChanged({
            if ($G.Loading -or $G.cbKnlmRemove.SelectedIndex -lt 0) { return }
            $v = [string]$Choices['knlm_remove'].Values[$G.cbKnlmRemove.SelectedIndex]
            Edit-Selected { param($it) $it.KnlmRemove = $v }
        })
    $G.cbKnlmAdapt.Add_SelectionChanged({
            if ($G.Loading -or $G.cbKnlmAdapt.SelectedIndex -lt 0) { return }
            $v = [string]$Choices['knlm_adapt'].Values[$G.cbKnlmAdapt.SelectedIndex]
            Edit-Selected { param($it) $it.KnlmAdapt = $v }
        })
    $G.chkSkin.Add_Click({
            if ($G.Loading) { return }
            $v = '0'
            if ($G.chkSkin.IsChecked) { $v = '1' }
            Edit-Selected { param($it) $it.KnlmSkin = $v }
        })
    $G.chkLowLight.Add_Click({
            if ($G.Loading) { return }
            $v = '0'
            if ($G.chkLowLight.IsChecked) { $v = '1' }
            Edit-Selected { param($it) $it.KnlmLowLight = $v }
        })
    $G.cbGrainShape.Add_SelectionChanged({
            if ($G.Loading -or $G.cbGrainShape.SelectedIndex -lt 0) { return }
            $v = [string]$GrainShapes[$G.cbGrainShape.SelectedIndex]
            Edit-Selected { param($it) $it.GrainShape = $v }
        })
    $G.cbGrainColor.Add_SelectionChanged({
            if ($G.Loading -or $G.cbGrainColor.SelectedIndex -lt 0) { return }
            $v = [string]$Choices.grain_color.Values[$G.cbGrainColor.SelectedIndex]
            Edit-Selected { param($it) $it.GrainColor = $v }
        })
    $G.chkProtect.Add_Click({
            if ($G.Loading) { return }
            $v = '0'
            if ($G.chkProtect.IsChecked) { $v = '1' }
            Edit-Selected { param($it) $it.KnlmProtect = $v }
        })
    $G.chkKnlmAuto.Add_Click({
            if ($G.Loading) { return }
            $v = '0'
            if ($G.chkKnlmAuto.IsChecked) { $v = '1' }
            Edit-Selected { param($it) $it.KnlmAuto = $v }
        })
    $G.cbKnlmScale.Add_SelectionChanged({
            if ($G.Loading -or $G.cbKnlmScale.SelectedIndex -lt 0) { return }
            $v = [double]$KnlmScales[$G.cbKnlmScale.SelectedIndex]
            Edit-Selected { param($it) $it.KnlmScale = $v }
        })
    $G.cbKnlmD.Add_SelectionChanged({
            if ($G.Loading -or $G.cbKnlmD.SelectedIndex -lt 0) { return }
            $v = [string]$Choices['knlm_d'].Values[$G.cbKnlmD.SelectedIndex]
            Edit-Selected { param($it) $it.KnlmD = $v }
        })
    $G.cbKnlmA.Add_SelectionChanged({
            if ($G.Loading -or $G.cbKnlmA.SelectedIndex -lt 0) { return }
            $v = [string]$Choices['knlm_a'].Values[$G.cbKnlmA.SelectedIndex]
            Edit-Selected { param($it) $it.KnlmA = $v }
        })
    $G.btnResetVideo.Add_Click({ Reset-Section 'video' })
    $G.btnResetOutput.Add_Click({ Reset-Section 'output' })
    $G.cbCrfPick.Add_SelectionChanged({
            if ($G.Loading -or $G.cbCrfPick.SelectedIndex -lt 0) { return }
            $v = [int]$G.CrfVals[$G.cbCrfPick.SelectedIndex]
            if ($v -lt 0) { $G.tbCrf.Focus(); return }
            Edit-Selected { param($it) $it.Crf = $v }
        })
    $G.cbOutWhere.Add_SelectionChanged({
            if ($G.Loading -or $G.cbOutWhere.SelectedIndex -lt 0) { return }
            if ($G.cbOutWhere.SelectedIndex -eq 0) { Edit-Selected { param($it) $it.OutDir = '' }; return }
            $G.dpOutDir.IsEnabled = $true
            $v = $G.tbOutDir.Text.Trim()
            if ($v -eq '') { $v = [string](Get-Config $G.Here)['DEF_OUT_DIR'] }
            if ($v -eq '') { $G.tbOutDir.Focus(); return }
            Edit-Selected { param($it) $it.OutDir = $v }
        })
    $G.btnOutBrowse.Add_Click({
            Add-Type -AssemblyName System.Windows.Forms
            $d = New-Object System.Windows.Forms.FolderBrowserDialog
            $d.Description = 'Folder for the finished files'
            if ($G.tbOutDir.Text.Trim() -ne '' -and (Test-Path -LiteralPath $G.tbOutDir.Text.Trim())) { $d.SelectedPath = $G.tbOutDir.Text.Trim() }
            if ($d.ShowDialog() -eq 'OK') {
                $v = $d.SelectedPath
                Edit-Selected { param($it) $it.OutDir = $v }
            }
        })
    $G.tbOutDir.Add_LostFocus({
            if ($G.Loading -or $G.cbOutWhere.SelectedIndex -ne 1) { return }
            $v = $G.tbOutDir.Text.Trim().Trim('"')
            if ($v -ne '' -and $v -notmatch '^([A-Za-z]:\\|\\\\)') { Gui-Msg 'Output folder: a full path like D:\AV1 or \\NAS\Films.'; return }
            if ($v -match '[*?"<>|%!]') { Gui-Msg 'Output folder: these characters cannot be used: * ? " < > | % !'; return }
            Edit-Selected { param($it) $it.OutDir = $v }
        })
    $G.tbOutName.Add_TextChanged({
            if ($G.Loading) { return }
            $v = $G.tbOutName.Text.Trim()
            if (-not (Test-OutName $v)) { $G.txtOutPreview.Text = (T 'Not usable: a name cannot be empty or contain \ / : * ? " < > | % ! ^ &'); return }
            foreach ($it in @($G.lvQueue.SelectedItems)) { $it.OutName = $v }
            $first = @($G.lvQueue.SelectedItems)
            if ($first.Count -gt 0) { $G.txtOutPreview.Text = (T 'Will be:') + ' ' + (Get-OutPreview $first[0]) }
        })
    $G.cbOutExists.Add_SelectionChanged({
            if ($G.Loading -or $G.cbOutExists.SelectedIndex -lt 0) { return }
            $v = $Choices.out_exists.Values[$G.cbOutExists.SelectedIndex]
            Edit-Selected { param($it) $it.OutExists = $v }
        })
    $G.btnCopyCmd.Add_Click({ try { [System.Windows.Clipboard]::SetText($G.tbCmd.Text) } catch { } })
    $G.tabDetails.Add_SelectionChanged({
            param($sender, $e)
            if ($e.OriginalSource -ne $G.tabDetails) { return }
            $first = @($G.lvQueue.SelectedItems)
            if ($first.Count -gt 0) { Fill-LazyTab $first[0] }
        })
    $G.btnResetAudio.Add_Click({ Reset-Section 'audio' })
    $G.cbAudFormat.Add_SelectionChanged({
            if ($G.Loading -or $G.cbAudFormat.SelectedIndex -lt 0) { return }
            $v = $Choices.audio_format.Values[$G.cbAudFormat.SelectedIndex]
            Edit-Selected { param($it) $it.AudFormat = $v }
        })
    $G.cbAudChannels.Add_SelectionChanged({
            if ($G.Loading -or $G.cbAudChannels.SelectedIndex -lt 0) { return }
            $v = $Choices.audio_channels.Values[$G.cbAudChannels.SelectedIndex]
            Edit-Selected { param($it) $it.AudChannels = $v }
        })
    $G.chkAudNorm.Add_Click({
            if ($G.Loading) { return }
            $v = '0'
            if ($G.chkAudNorm.IsChecked) { $v = '1' }
            Edit-Selected { param($it) $it.AudNorm = $v }
        })
    $G.cbAudLoud.Add_SelectionChanged({
            if ($G.Loading -or $G.cbAudLoud.SelectedIndex -lt 0) { return }
            $v = $AudLouds[$G.cbAudLoud.SelectedIndex]
            Edit-Selected { param($it) $it.AudLoud = $v }
        })
    $G.cbAudDialog.Add_SelectionChanged({
            if ($G.Loading -or $G.cbAudDialog.SelectedIndex -lt 0) { return }
            $v = $AudDialogs[$G.cbAudDialog.SelectedIndex]
            Edit-Selected { param($it) $it.AudDialog = $v }
        })
    $G.tbAudKbps.Add_TextChanged({
            if ($G.Loading) { return }
            $t = $G.tbAudKbps.Text.Trim()
            $n = 0
            if ($t -ne '' -and -not ([int]::TryParse($t, [ref]$n) -and $n -ge 32 -and $n -le 1024)) { return }
            foreach ($it in @($G.lvQueue.SelectedItems)) { $it.AudKbps = $t }
        })
    $G.btnResetGrain.Add_Click({ Reset-Section 'grain' })
    $G.btnResetAdv.Add_Click({ Reset-Section 'adv' })
    $G.cbSceneCrf.Add_SelectionChanged({
            if ($G.Loading -or $G.cbSceneCrf.SelectedIndex -lt 0) { return }
            $v = $Choices.scene_crf.Values[$G.cbSceneCrf.SelectedIndex]
            Edit-Selected { param($it) $it.SceneCrf = $v }
        })
    $G.chkSceneKf.Add_Click({
            if ($G.Loading) { return }
            $v = '0'
            if ($G.chkSceneKf.IsChecked) { $v = '1' }
            Edit-Selected { param($it) $it.SceneKf = $v }
        })
    $G.cbSimpleQ.Add_SelectionChanged({
            if ($G.Loading -or $G.cbSimpleQ.SelectedIndex -lt 0) { return }
            $qi = $G.cbSimpleQ.SelectedIndex
            Edit-Selected { param($it) $it.Crf = Get-SimpleCrf $it.Workflow $qi }
        })
    $G.btnSimple.Add_Click({
            $G.Simple = -not $G.Simple
            if ($G.Simple) { Set-ConfigValue 'UI_SIMPLE' '1' } else { Set-ConfigValue 'UI_SIMPLE' '0' }
            Apply-ViewMode
        })
    $G.btnHistory.Add_Click({ Show-History })
    $G.bdStrip.Add_MouseLeftButtonUp({ Show-Page 'encoding' })
    $G.btnAbout.Add_Click({ Show-About })
    $G.btnUp.Add_Click({ Move-Selected -1 })
    $G.btnDown.Add_Click({ Move-Selected 1 })
    $G.btnOpenOut.Add_Click({ if ([string]$G.LastOut -ne '' -and (Test-Path -LiteralPath $G.LastOut)) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"' + $G.LastOut + '"') } })
    $G.btnPlayOut.Add_Click({ if ([string]$G.LastOut -ne '' -and (Test-Path -LiteralPath $G.LastOut)) { Start-Process -FilePath $G.LastOut } })
    $G.btnDiag.Add_Click({
            try { [System.Windows.Clipboard]::SetText((Get-Diagnostics)); Gui-Msg 'Diagnostics copied. Paste them into a GitHub issue or a message. They contain your settings and folder paths, so look them over first.' }
            catch { Gui-Msg ('Could not copy: ' + $_.Exception.Message) }
        })
    $G.tbKeyint.Add_TextChanged({
            if ($G.Loading) { return }
            $t = $G.tbKeyint.Text.Trim()
            if ($t -eq '' -or $t -match '^-?\d+s?$') { foreach ($it in @($G.lvQueue.SelectedItems)) { $it.Keyint = $t } }
        })
    $G.tbSvtParams.Add_TextChanged({
            if ($G.Loading) { return }
            $t = ($G.tbSvtParams.Text -replace '\s+', ' ').Trim()
            foreach ($it in @($G.lvQueue.SelectedItems)) { $it.SvtParams = $t }
            $first = @($G.lvQueue.SelectedItems)
            if ($first.Count -gt 0) { $G.txtParams.Text = Get-ParamsNote $first[0] }
        })
    $G.tbCrf.Add_TextChanged({
            if ($G.Loading) { return }
            $t = $G.tbCrf.Text.Trim()
            $v = 0
            if ($t -eq '') { $v = 0 }
            elseif (-not ([int]::TryParse($t, [ref]$v) -and $v -ge 1 -and $v -le 63)) { return }
            foreach ($it in @($G.lvQueue.SelectedItems)) { $it.Crf = $v; Update-ItemText $it }
            $G.lvQueue.Items.Refresh()
        })
    $G.cbAudio.Add_SelectionChanged({
            if ($G.Loading -or $G.cbAudio.SelectedIndex -lt 0) { return }
            $a = $G.cbAudio.SelectedIndex
            Edit-Selected { param($it) $it.AudioIdx = $a }
        })
    $G.cbAud2Mode.Add_SelectionChanged({
            if ($G.Loading -or $G.cbAud2Mode.SelectedIndex -lt 0) { return }
            $v = $AudSeconds[$G.cbAud2Mode.SelectedIndex]
            Edit-Selected { param($it) $it.AudSecond = $v }
        })
    $G.cbAudio2.Add_SelectionChanged({
            if ($G.Loading -or $G.cbAudio2.SelectedIndex -lt 0) { return }
            $a = $G.cbAudio2.SelectedIndex - 1
            if ($a -lt 0) { $a = -2 }
            Edit-Selected { param($it) $it.AudioIdx2 = $a }
        })
    $G.btnSubToggle.Add_Click({
            Edit-Subs { param($list, $src) if ($list.Contains($src)) { $list.Remove($src) } else { [void]$list.Add($src) } }
        })
    $G.lbSubs.Add_MouseDoubleClick({
            Edit-Subs { param($list, $src) if ($list.Contains($src)) { $list.Remove($src) } else { [void]$list.Add($src) } }
        })
    $G.btnSubUp.Add_Click({
            Edit-Subs { param($list, $src) $i = $list.IndexOf($src); if ($i -gt 0) { $list.RemoveAt($i); $list.Insert($i - 1, $src) } }
        })
    $G.btnSubDown.Add_Click({
            Edit-Subs { param($list, $src) $i = $list.IndexOf($src); if ($i -ge 0 -and $i -lt $list.Count - 1) { $list.RemoveAt($i); $list.Insert($i + 1, $src) } }
        })
    $G.cbSubOcr.Add_SelectionChanged({
            if ($G.Loading -or $G.cbSubOcr.SelectedIndex -lt 0) { return }
            $v = [string]$Choices.sub_ocr.Values[$G.cbSubOcr.SelectedIndex]
            Edit-Selected { param($it) $it.SubOcr = $v }
        })
    $G.btnSubOcrTest.Add_Click({ Test-SubOcr })
    $G.chkSubOcrLearn.Add_Click({ $v = '0'; if ([bool]$G.chkSubOcrLearn.IsChecked) { $v = '1' }; Edit-Selected { param($it) $it.OcrLearn = $v } })
    $G.chkSubOcrFixes.Add_Click({ $v = '0'; if ([bool]$G.chkSubOcrFixes.IsChecked) { $v = '1' }; Edit-Selected { param($it) $it.OcrFixes = $v } })
    $G.btnSubOcrHist.Add_Click({ Show-OcrHistory })
    $G.chkSubOcrWords.Add_Click({ $v = '0'; if ([bool]$G.chkSubOcrWords.IsChecked) { $v = '1' }; Edit-Selected { param($it) $it.OcrWords = $v } })
    $G.chkSubOcrInk.Add_Click({ $v = '0'; if ([bool]$G.chkSubOcrInk.IsChecked) { $v = '1' }; Edit-Selected { param($it) $it.OcrInk = $v } })
    $G.btnSubWords.Add_Click({ Add-WordBase })
    $G.btnSubOcrNow.Add_Click({ Save-SubSrt })
    $G.btnSubRefresh.Add_Click({ Refresh-SideSubs })
    $G.btnSubAdd.Add_Click({ Add-SubFiles })
    $G.btnSubConvert.Add_Click({ Convert-SubFiles })
    $G.cbSubDefault.Add_SelectionChanged({
            if ($G.Loading -or $G.cbSubDefault.SelectedIndex -lt 0) { return }
            $sel = @($G.lvQueue.SelectedItems)
            if ($sel.Count -ne 1) { return }
            $sel[0].SubDefault = [int]$G.SubDefRows[$G.cbSubDefault.SelectedIndex]
            $keepSel = -1
            if ($G.lbSubs.SelectedIndex -ge 0) { $keepSel = [int]$G.SubRows[$G.lbSubs.SelectedIndex] }
            $G.Loading = $true
            try { Fill-Subs $sel[0] $keepSel $false } finally { $G.Loading = $false }
        })

    $G.btnSettings.Add_Click({ Show-Settings })
    $G.btnSetup.Add_Click({ Show-Setup; Fill-AppDefaults })
    $G.btnStart.Add_Click({ Start-Engine @($G.Queue) $false })
    $G.btnPause.Add_Click({ Switch-Pause })
    $G.btnStop.Add_Click({
            if ($null -ne $G.JobDir) { [System.IO.File]::WriteAllText((Join-Path $G.JobDir 'stop.flag'), 'stop') }
            $G.btnStop.IsEnabled = $false
            Append-Log "---- The queue stops after the current file. ----`r`n"
        })
    $G.btnAbort.Add_Click({
            $ans = Show-Ask 'Abort' "Stop the encoder now?`n`nA video stream that already finished is kept, so the file resumes at audio and mux next time. A half-encoded video is lost." @('Yes', 'No')
            if ($ans -eq 'Yes') { Stop-Engine }
        })
    $G.btnAnalyse.Add_Click({
            $sel = @($G.lvQueue.SelectedItems | Where-Object { $_.Workflow -ne 5 })
            if ($sel.Count -eq 0) { Gui-Msg 'Select one or more films first [anime has no grain plan].'; return }
            $have = @($sel | Where-Object { Test-Path -LiteralPath (Join-Path (Get-PlanDir $_) 'plan.csv') })
            if ($have.Count -gt 0) {
                $ans = Show-Ask 'Analyse plan' ('{0} of the selected files already have a grain plan. Analyse them again? Hand edits are lost [the scene and grain scan is reused, so it is quick].' -f $have.Count) @('Yes', 'No', 'Cancel')
                if ($ans -eq 'Cancel') { return }
                if ($ans -eq 'Yes') {
                    foreach ($it in $have) {
                        $pd = Get-PlanDir $it
                        foreach ($f in @('plan.csv', 'plan_original.csv', 'grain_timed.tbl')) { Remove-Item -LiteralPath (Join-Path $pd $f) -Force -ErrorAction SilentlyContinue }
                    }
                }
                else { $sel = @($sel | Where-Object { $have -notcontains $_ }) }
            }
            if ($sel.Count -gt 0) { Start-Engine $sel $true }
        })
    $G.btnPlan.Add_Click({
            $sel = @($G.lvQueue.SelectedItems)
            if ($sel.Count -gt 0) { Show-PlanEditor $sel[0] }
        })
    $G.btnDoneCancel.Add_Click({
            $G.DoneAt = $null
            $G.dpDone.Visibility = 'Collapsed'
            if (-not $G.Running) { $G.Timer.Stop() }
            Append-Log "---- Sleep / shut down cancelled. ----`r`n"
        })
    $G.btnCopyLog.Add_Click({ try { [System.Windows.Clipboard]::SetText($G.tbLog.Text) } catch { } })
    $G.btnClearLog.Add_Click({ $G.tbLog.Clear(); $G.LogChars = 0 })
    $G.btnLogs.Add_Click({
            $d = Join-Path $G.Here 'logs'
            New-Item -ItemType Directory -Force -Path $d | Out-Null
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $d + '"')
        })
    $G.btnReel.Add_Click({ if ($G.ReelPath -and (Test-Path -LiteralPath $G.ReelPath)) { Start-Process -FilePath $G.ReelPath } })
    $G.btnApprove.Add_Click({ Send-Answer 'Y' })
    $G.btnHold.Add_Click({ Send-Answer 'H' })
    $G.btnSkip.Add_Click({ Send-Answer 'N' })

    $G.Timer = New-Object System.Windows.Threading.DispatcherTimer
    $G.Timer.Interval = [TimeSpan]::FromMilliseconds(250)
    $G.Timer.Add_Tick({ On-Tick })

    $G.Win.Add_ContentRendered({
            Ask-FirstChoice
            Restore-Queue
            $st = Get-ComponentStatus
            if (-not $st.Complete -and [string](Get-Config $G.Here)['SETUP_SHOWN'] -ne '1') {
                Gui-Msg 'Welcome. The encoder can download and set up everything it needs [ffmpeg, VapourSynth, and SVT-AV1 compiled on this PC] into its own folders. Press "Set up everything" in the next window. Your grain tables go into the tables folder.'
                Show-Setup
            }
            elseif (-not (Test-Path -LiteralPath $G.Cfg['SVT_EXE'])) {
                Gui-Msg 'SvtAv1EncApp.exe was not found. Use Setup and updates to build it, or set its path in Settings.'
            }
            Check-UpdatesQuietly
        })
    $G.Win.Add_Closing({
            param($s, $e)
            if (-not $G.Running) { return }
            if ($null -ne $G.Engine) { Gui-Msg 'The encode keeps running in its console window. Close that window to stop it.'; return }
            $ans = Show-Ask 'RazAV1' 'The encoder runs inside this window. Closing it stops the encode. Abort and close?' @('Yes', 'No')
            if ($ans -eq 'Yes') { Stop-Engine; if ($null -ne $G.Proc) { $G.Proc.CloseLog() } }
            else { $e.Cancel = $true }
        })
    [void]$G.Win.ShowDialog()
}
