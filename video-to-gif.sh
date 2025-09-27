#!/bin/bash

# Configuration
DEFAULT_OUTPUT_DIR="$HOME/Pictures"
TEMP_DIR="/tmp/gif_conversion_$"

# Supported video formats
SUPPORTED_FORMATS="mp4|mkv|avi|mov|wmv|flv|webm|m4v|3gp|ogv|ts|mts|m2ts|vob|asf|rm|rmvb|divx|xvid|f4v"

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Cleanup function
cleanup() {
  rm -rf "$TEMP_DIR"
}
trap cleanup EXIT

# Logging function
log() {
  echo -e "${BLUE}[INFO]${NC} $1"
}

error() {
  echo -e "${RED}[ERROR]${NC} $1" >&2
}

warning() {
  echo -e "${YELLOW}[WARNING]${NC} $1"
}

success() {
  echo -e "${GREEN}[SUCCESS]${NC} $1"
}

# Show usage information
show_usage() {
  echo "Usage: $0 <input_video> [options]"
  echo
  echo "Arguments:"
  echo "  input_video         Path to input video file"
  echo
  echo "Supported formats:"
  echo "  MP4, MKV, AVI, MOV, WMV, FLV, WebM, M4V, 3GP, OGV, TS, MTS, M2TS,"
  echo "  VOB, ASF, RM, RMVB, DivX, XviD, F4V"
  echo
  echo "Options:"
  echo "  -h, --help         Show this help message"
  echo "  -o, --output DIR   Output directory (default: $DEFAULT_OUTPUT_DIR)"
  echo "  -r, --resolution RES Output resolution: 360p, 480p, 640p, 720p, 1080p, 1440p, 2160p, original (default: original)"
  echo "  -f, --fps NUM      Frame rate (default: 30)"
  echo "  -s, --start TIME   Start time (HH:MM:SS or seconds)"
  echo "  -d, --duration TIME Duration (HH:MM:SS or seconds)"
  echo "  -c, --colors NUM   Color palette size (default: 256, max: 256)"
  echo "  -t, --threads NUM  Number of threads (default: auto-detect)"
  echo "  -q, --quality STR  Quality preset: low, medium, high, max (overrides other settings)"
  echo "  --optimize LEVEL   Optimization level: basic, advanced, extreme (default: advanced)"
  echo "  --motion-blur      Add motion blur for smoother animation"
  echo "  --dedup            Remove duplicate frames (reduces size)"
  echo "  --lossy NUM        Lossy compression level 0-200 (requires gifsicle, lower=better quality)"
  echo
  echo "Examples:"
  echo "  $0 video.mkv -r 720p -f 15 --optimize extreme"
  echo "  $0 movie.avi -q high -s 10 -d 30 --motion-blur --dedup"
  echo "  $0 clip.webm -r 1080p -f 25 -c 128 --lossy 80"
}

# Dependency check
check_dependencies() {
  local deps=("ffmpeg" "ffprobe")
  for dep in "${deps[@]}"; do
    if ! command -v "$dep" &> /dev/null; then
      error "$dep is required but not installed"
      exit 1
    fi
  done
}

# Validate input file
validate_input() {
  local file="$1"

  if [[ ! -f "$file" ]]; then
    error "File does not exist: $file"
    return 1
  fi

  if [[ ! -r "$file" ]]; then
    error "File is not readable: $file"
    return 1
  fi

  # Get file extension
  local extension="${file##*.}"
  extension=$(echo "$extension" | tr '[:upper:]' '[:lower:]')

  # Check if format is supported
  if ! echo "$extension" | grep -qE "^($SUPPORTED_FORMATS)$"; then
    error "Unsupported video format: .$extension"
    error "Supported formats: MP4, MKV, AVI, MOV, WMV, FLV, WebM, M4V, 3GP, OGV, TS, MTS, M2TS, VOB, ASF, RM, RMVB, DivX, XviD, F4V"
    return 1
  fi

  # Check if file is a valid video using ffprobe
  if ! ffprobe -v quiet -select_streams v:0 -show_entries stream=codec_type -of csv=p=0 "$file" 2> /dev/null | grep -q "video"; then
    error "File is not a valid video or has no video stream: $file"
    return 1
  fi

  return 0
}

# Get video information
get_video_info() {
  local file="$1"
  local width height fps duration

  width=$(ffprobe -v quiet -select_streams v:0 -show_entries stream=width -of csv=p=0 "$file")
  height=$(ffprobe -v quiet -select_streams v:0 -show_entries stream=height -of csv=p=0 "$file")
  fps=$(ffprobe -v quiet -select_streams v:0 -show_entries stream=avg_frame_rate -of csv=p=0 "$file" | awk -F'/' '{if($2>0) print $1/$2; else print 30}')
  duration=$(ffprobe -v quiet -show_entries format=duration -of csv=p=0 "$file")

  echo "$width" "$height" "$fps" "$duration"
}

# Convert resolution preset to dimensions
get_resolution_dimensions() {
  local preset="$1"

  case "$preset" in
    360p)
      echo "640x360"
      ;;
    480p)
      echo "854x480"
      ;;
    640p)
      echo "1138x640"
      ;;
    720p)
      echo "1280x720"
      ;;
    1080p)
      echo "1920x1080"
      ;;
    1440p)
      echo "2560x1440"
      ;;
    2160p)
      echo "3840x2160"
      ;;
    original)
      echo "original"
      ;;
    *)
      error "Invalid resolution preset: $preset"
      error "Valid presets: 360p, 480p, 640p, 720p, 1080p, 1440p, 2160p, original"
      return 1
      ;;
  esac
}
# Apply quality presets
apply_quality_preset() {
  local preset="$1"

  case "$preset" in
    low)
      resolution="480p"
      fps="10"
      colors="128"
      ;;
    medium)
      resolution="640p"
      fps="15"
      colors="256"
      ;;
    high)
      resolution="720p"
      fps="20"
      colors="256"
      ;;
    max)
      resolution="original"
      fps="25"
      colors="256"
      ;;
    *)
      error "Invalid quality preset: $preset (valid: low, medium, high, max)"
      return 1
      ;;
  esac
}

# Advanced optimization filters
get_optimization_filters() {
  local level="$1"
  local motion_blur="$2"
  local base_filter="$3"

  local filters="$base_filter"

  # Add motion blur for smoothness
  if [[ "$motion_blur" == "true" ]]; then
    filters="$filters,minterpolate=fps=60:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1"
  fi

  case "$level" in
    basic)
      # Basic optimization - just lanczos scaling
      ;;
    advanced)
      # Advanced - add noise reduction and sharpening
      filters="$filters,hqdn3d=4:3:6:4.5,unsharp=5:5:0.8:3:3:0.4"
      ;;
    extreme)
      # Extreme - full processing chain
      filters="$filters,hqdn3d=4:3:6:4.5,unsharp=5:5:1.0:3:3:0.6,eq=contrast=1.1:brightness=0.02:saturation=1.05"
      ;;
    *)
      warning "Unknown optimization level: $level, using advanced"
      filters="$filters,hqdn3d=4:3:6:4.5,unsharp=5:5:0.8:3:3:0.4"
      ;;
  esac

  echo "$filters"
}

# Smart frame rate optimization
optimize_frame_rate() {
  local input_file="$1"
  local target_fps="$2"
  local duration="$3"

  # Calculate optimal fps based on content and duration
  local scene_changes
  scene_changes=$(ffprobe -v quiet -show_entries packet=flags -select_streams v:0 -of csv=p=0 "$input_file" | grep -c "K" || echo "100")

  # For short clips with many scene changes, maintain higher fps
  if (($(echo "$duration < 5" | bc -l 2> /dev/null || echo 0))) && ((scene_changes > 50)); then
    target_fps=$(echo "$target_fps * 1.2" | bc -l 2> /dev/null || echo "$target_fps")
    target_fps=${target_fps%.*} # Remove decimal
  fi

  echo "$target_fps"
}

# Optimized multi-threaded conversion with advanced options
convert_to_gif() {
  local input="$1"
  local output="$2"
  local base_scale_filter="$3"
  local fps="$4"
  local colors="$5"
  local start_time="$6"
  local duration="$7"
  local threads="$8"
  local optimize_level="$9"
  local motion_blur="${10}"
  local dedup="${11}"
  local lossy="${12}"

  mkdir -p "$TEMP_DIR"
  local palette="$TEMP_DIR/palette.png"
  local temp_gif="$TEMP_DIR/temp.gif"

  # Build time options
  local time_opts=""
  [[ -n "$start_time" ]] && time_opts="-ss $start_time"
  [[ -n "$duration" ]] && time_opts="$time_opts -t $duration"

  # Get optimized filters
  local full_filter
  full_filter=$(get_optimization_filters "$optimize_level" "$motion_blur" "$base_scale_filter")

  log "Generating optimized color palette..."

  # Two-pass palette generation for better color distribution
  local palette_filter="$full_filter,fps=$fps"

  # Add split for deduplication analysis if enabled
  if [[ "$dedup" == "true" ]]; then
    palette_filter="$palette_filter,mpdecimate=hi=64*12:lo=64*5:frac=0.33"
  fi

  # Generate palette with advanced stats
  if ! ffmpeg -v error -y $time_opts -i "$input" \
    -threads "$threads" \
    -vf "$palette_filter,palettegen=max_colors=$colors:stats_mode=full:reserve_transparent=0" \
    "$palette"; then
    error "Failed to generate color palette"
    return 1
  fi

  log "Converting to GIF with advanced optimizations..."

  # Advanced conversion with optimized settings
  local conversion_filter="$full_filter,fps=$fps"

  # Add deduplication if enabled
  if [[ "$dedup" == "true" ]]; then
    conversion_filter="$conversion_filter,mpdecimate=hi=64*12:lo=64*5:frac=0.33"
  fi

  conversion_filter="$conversion_filter [x]; [x][1:v] paletteuse=dither=sierra2_4a:bayer_scale=5:diff_mode=rectangle:alpha_threshold=128:new=1"

  if ! ffmpeg -v error -y $time_opts -i "$input" -i "$palette" \
    -threads "$threads" \
    -lavfi "$conversion_filter" \
    -f gif \
    "$temp_gif"; then
    error "Failed to convert to GIF"
    return 1
  fi

  # Post-processing optimization
  if command -v gifsicle &> /dev/null; then
    log "Post-processing with gifsicle..."

    local gifsicle_opts="-O3 --colors $colors"

    # Add lossy compression if specified
    if [[ -n "$lossy" ]] && [[ "$lossy" != "0" ]]; then
      gifsicle_opts="$gifsicle_opts --lossy=$lossy"
    fi

    # Additional optimizations
    gifsicle_opts="$gifsicle_opts --optimize=3 --no-comments --no-names --same-delay --same-loopcount"

    if gifsicle $gifsicle_opts "$temp_gif" > "$output" 2> /dev/null; then
      log "Gifsicle optimization completed"
    else
      warning "Gifsicle optimization failed, using unoptimized version"
      mv "$temp_gif" "$output"
    fi
  else
    mv "$temp_gif" "$output"
    if [[ -n "$lossy" ]] && [[ "$lossy" != "0" ]]; then
      warning "gifsicle not found - lossy compression unavailable"
    fi
  fi

  return 0
}

# Parse command line arguments
parse_arguments() {
  if [[ $# -eq 0 ]]; then
    show_usage
    exit 1
  fi

  input_file=""
  output_dir="$DEFAULT_OUTPUT_DIR"
  resolution="original"
  fps="30"
  start_time=""
  duration=""
  colors="256"
  threads=$(nproc 2> /dev/null || echo "4")
  quality_preset=""
  optimize_level="advanced"
  motion_blur="false"
  dedup="false"
  lossy=""

  while [[ $# -gt 0 ]]; do
    case $1 in
      -h | --help)
        show_usage
        exit 0
        ;;
      -o | --output)
        output_dir="$2"
        shift 2
        ;;
      -r | --resolution)
        resolution="$2"
        shift 2
        ;;
      -f | --fps)
        fps="$2"
        shift 2
        ;;
      -s | --start)
        start_time="$2"
        shift 2
        ;;
      -d | --duration)
        duration="$2"
        shift 2
        ;;
      -c | --colors)
        colors="$2"
        shift 2
        ;;
      -t | --threads)
        threads="$2"
        shift 2
        ;;
      -q | --quality)
        quality_preset="$2"
        shift 2
        ;;
      --optimize)
        optimize_level="$2"
        shift 2
        ;;
      --motion-blur)
        motion_blur="true"
        shift
        ;;
      --dedup)
        dedup="true"
        shift
        ;;
      --lossy)
        lossy="$2"
        shift 2
        ;;
      -*)
        error "Unknown option: $1"
        show_usage
        exit 1
        ;;
      *)
        if [[ -z "$input_file" ]]; then
          input_file="$1"
        else
          error "Multiple input video files specified"
          show_usage
          exit 1
        fi
        shift
        ;;
    esac
  done

  if [[ -z "$input_file" ]]; then
    error "Input video file is required"
    show_usage
    exit 1
  fi

  # Expand tilde in paths
  input_file="${input_file/#\~/$HOME}"
  output_dir="${output_dir/#\~/$HOME}"

  # Validate numeric parameters
  if ! [[ "$fps" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    error "Invalid fps value: $fps"
    exit 1
  fi

  if ! [[ "$colors" =~ ^[0-9]+$ ]] || [[ "$colors" -lt 2 ]] || [[ "$colors" -gt 256 ]]; then
    error "Colors must be between 2 and 256"
    exit 1
  fi

  if ! [[ "$threads" =~ ^[0-9]+$ ]] || [[ "$threads" -lt 1 ]]; then
    error "Threads must be a positive integer"
    exit 1
  fi

  # Validate optimization level
  if [[ "$optimize_level" != "basic" ]] && [[ "$optimize_level" != "advanced" ]] && [[ "$optimize_level" != "extreme" ]]; then
    error "Invalid optimization level: $optimize_level (valid: basic, advanced, extreme)"
    exit 1
  fi

  # Validate lossy parameter
  if [[ -n "$lossy" ]]; then
    if ! [[ "$lossy" =~ ^[0-9]+$ ]] || [[ "$lossy" -lt 0 ]] || [[ "$lossy" -gt 200 ]]; then
      error "Lossy compression must be between 0 and 200"
      exit 1
    fi
  fi
  if [[ "$resolution" != "original" ]]; then
    if ! get_resolution_dimensions "$resolution" > /dev/null 2>&1; then
      exit 1
    fi
  fi

  # Apply quality preset if specified (but don't override explicitly set values)
  if [[ -n "$quality_preset" ]]; then
    local preset_resolution="$resolution"
    local preset_fps="$fps"
    local preset_colors="$colors"

    apply_quality_preset "$quality_preset" || exit 1

    # Restore explicitly set values
    if [[ "$preset_resolution" != "original" ]]; then
      resolution="$preset_resolution"
    fi
    if [[ "$preset_fps" != "30" ]]; then
      fps="$preset_fps"
    fi
    if [[ "$preset_colors" != "256" ]]; then
      colors="$preset_colors"
    fi
  fi
}

# Main function
main() {
  log "Universal Video to GIF Converter"

  check_dependencies

  # Parse command line arguments
  parse_arguments "$@"

  # Validate input file
  if ! validate_input "$input_file"; then
    exit 1
  fi

  # Create output directory if needed
  if [[ ! -d "$output_dir" ]]; then
    log "Creating output directory: $output_dir"
    mkdir -p "$output_dir" || {
      error "Failed to create output directory"
      exit 1
    }
  fi

  # Get original video info
  read -r orig_width orig_height orig_fps orig_duration <<< "$(get_video_info "$input_file")"

  # Get video format info
  local format_name
  format_name=$(ffprobe -v quiet -show_entries format=format_name -of csv=p=0 "$input_file" 2> /dev/null || echo "unknown")
  local codec_name
  codec_name=$(ffprobe -v quiet -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 "$input_file" 2> /dev/null || echo "unknown")

  # Optimize frame rate based on content (no limits)
  fps=$(optimize_frame_rate "$input_file" "$fps" "$orig_duration")

  # Build scale filter
  if [[ "$resolution" == "original" ]]; then
    scale_filter="scale=${orig_width}:${orig_height}:flags=lanczos"
    actual_resolution="${orig_width}x${orig_height}"
  else
    actual_resolution=$(get_resolution_dimensions "$resolution")
    scale_filter="scale=${actual_resolution}:flags=lanczos"
  fi

  # Generate output filename
  input_basename=$(basename "$input_file")
  input_basename="${input_basename%.*}"
  timestamp=$(date +"%Y%m%d_%H%M%S")

  # Build filename with settings
  res_suffix=""
  if [[ "$resolution" != "original" ]]; then
    res_suffix="_${resolution}"
  fi

  output_file="$output_dir/${input_basename}${res_suffix}_${fps}fps_${colors}c_${timestamp}.gif"

  # Display conversion info
  log "Input: ${orig_width}x${orig_height}, ${orig_fps} fps, ${orig_duration}s"
  log "Format: $format_name | Codec: $codec_name"
  log "Output: $output_file"

  if [[ "$resolution" == "original" ]]; then
    log "Resolution: ${orig_width}x${orig_height} (original)"
  else
    log "Resolution: $actual_resolution ($resolution)"
  fi

  log "Frame rate: ${fps} fps"
  log "Colors: $colors"
  log "Threads: $threads"
  log "Optimization: $optimize_level"
  [[ "$motion_blur" == "true" ]] && log "Motion blur: enabled"
  [[ "$dedup" == "true" ]] && log "Frame deduplication: enabled"
  [[ -n "$lossy" ]] && log "Lossy compression: $lossy"
  [[ -n "$start_time" ]] && log "Start time: $start_time"
  [[ -n "$duration" ]] && log "Duration: $duration"

  # Start conversion
  log "Starting optimized conversion..."
  start_time_conv=$(date +%s)

  if convert_to_gif "$input_file" "$output_file" "$scale_filter" "$fps" "$colors" "$start_time" "$duration" "$threads" "$optimize_level" "$motion_blur" "$dedup" "$lossy"; then
    end_time=$(date +%s)
    duration_conv=$((end_time - start_time_conv))

    # Get file sizes
    input_size=$(du -h "$input_file" | cut -f1)
    output_size=$(du -h "$output_file" | cut -f1)

    success "Conversion completed in ${duration_conv}s"
    success "Input: $input_size -> Output: $output_size"
    success "GIF saved: $output_file"
  else
    error "Conversion failed"
    exit 1
  fi
}

# Run main function
main "$@"
