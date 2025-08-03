#!/bin/bash

# Generic Audiobook Downloader for freeaudiobooks.top
# A self-sufficient, generic script that can download any audiobook from freeaudiobooks.top automatically.
#
# Usage: ./audiobook_downloader.sh <URL>
# Author: AI Assistant
# Version: 2.1 - Final

set -e  # Exit on any error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Check if URL is provided
if [ $# -eq 0 ]; then
    echo -e "${YELLOW}Generic Audiobook Downloader for freeaudiobooks.top${NC}"
    echo "=================================================="
    echo ""
    echo "Usage: $0 <audiobook_url>"
    echo ""
    echo "Examples:"
    echo "  $0 https://freeaudiobooks.top/O0-the-alloy-of-law-a01/"
    echo "  $0 https://freeaudiobooks.top/nJ-shadows-of-self-a01/"
    echo ""
    echo "Features:"
    echo "  • Fully generic - works with any audiobook URL"
    echo "  • Self-sufficient - no hardcoded data"
    echo "  • Automatic parsing of title and chapters"
    echo "  • Progress tracking with colored output"
    echo "  • Error handling and recovery"
    echo ""
    exit 1
fi

AUDIOBOOK_URL="$1"
API_URL="https://api.galaxyaudiobook.com/api/getMp3Link"

echo -e "${YELLOW}Generic Audiobook Downloader${NC}"
echo "=============================="
echo -e "Processing URL: ${BLUE}$AUDIOBOOK_URL${NC}"
echo ""

# Function to extract audiobook title from page
get_audiobook_title() {
    local url="$1"
    
    # Get title from the page
    local title=$(curl -s "$url" | grep -o '<title>[^<]*</title>' | sed 's/<title>//g' | sed 's/<\/title>//g' | sed 's/ audiobook.*//i' | sed 's/^THE //g' | sed 's/^[[:space:]]*//g' | sed 's/[[:space:]]*$//g')
    
    if [ -z "$title" ]; then
        # Fallback: extract from URL
        title=$(echo "$url" | sed 's/.*\///g' | sed 's/-a[0-9]*\/*$//g' | sed 's/^[a-zA-Z0-9]*-//g' | sed 's/-/ /g' | tr '[:lower:]' '[:upper:]')
    fi
    
    # Clean up title
    title=$(echo "$title" | sed 's/[^a-zA-Z0-9 -]//g' | sed 's/  */ /g' | sed 's/^[[:space:]]*//g' | sed 's/[[:space:]]*$//g')
    
    echo "$title"
}

# Function to extract chapter data from webpage
extract_chapter_data() {
    local url="$1"
    
    # Download the webpage and save to temp file
    local temp_file=$(mktemp)
    curl -s "$url" > "$temp_file"
    
    # Check if we have the tracks data
    if ! grep -q "tracks = \[" "$temp_file"; then
        echo "Error: Could not find tracks data in the webpage"
        rm -f "$temp_file"
        return 1
    fi
    
    # Extract the tracks section
    sed -n '/tracks = \[/,/\];/p' "$temp_file" > /tmp/tracks_section
    
    # Extract chapter information more carefully
    grep -o '"chapter_id": "[^"]*"' /tmp/tracks_section | sed 's/"chapter_id": "//g' | sed 's/"//g' > /tmp/chapter_ids
    grep -o '"name": "[^"]*"' /tmp/tracks_section | sed 's/"name": "//g' | sed 's/"//g' > /tmp/chapter_names  
    grep -o '"duration": "[^"]*"' /tmp/tracks_section | sed 's/"duration": "//g' | sed 's/"//g' > /tmp/chapter_durations
    
    # Check if we have data
    if [ ! -s /tmp/chapter_ids ] || [ ! -s /tmp/chapter_names ] || [ ! -s /tmp/chapter_durations ]; then
        echo "Error: Could not extract chapter data"
        rm -f "$temp_file" /tmp/tracks_section /tmp/chapter_ids /tmp/chapter_names /tmp/chapter_durations
        return 1
    fi
    
    # Combine the data, skipping entries with ID 0 (welcome messages)
    paste -d':' /tmp/chapter_ids /tmp/chapter_names /tmp/chapter_durations | grep -v '^0:' | grep -v '^:' | head -50
    
    # Cleanup
    rm -f "$temp_file" /tmp/tracks_section /tmp/chapter_ids /tmp/chapter_names /tmp/chapter_durations
}

# Function to get download link from API
get_download_link() {
    local chapter_id="$1"
    local server_type="2"
    
    # Skip if chapter_id is empty or invalid
    if [ -z "$chapter_id" ] || [ "$chapter_id" = "0" ]; then
        return 1
    fi
    
    # Make API request
    local response=$(curl -s -X POST "$API_URL" \
        -H "Content-Type: application/json; charset=utf-8" \
        -d "{\"chapterId\": $chapter_id, \"serverType\": $server_type}")
    
    # Extract the MP3 link from JSON response
    local mp3_link=$(echo "$response" | grep -o '"link_mp3":"[^"]*"' | sed 's/"link_mp3":"//g' | sed 's/"//g')
    
    echo "$mp3_link"
}

# Function to sanitize filename
sanitize_filename() {
    local filename="$1"
    # Remove or replace problematic characters
    echo "$filename" | sed 's/[<>:"/\\|?*]//g' | sed 's/  */ /g' | sed 's/^[[:space:]]*//g' | sed 's/[[:space:]]*$//g'
}

# Function to download file
download_file() {
    local chapter_info="$1"
    IFS=':' read -r chapter_id chapter_name duration <<< "$chapter_info"
    
    # Skip if any field is empty
    if [ -z "$chapter_id" ] || [ -z "$chapter_name" ] || [ "$chapter_id" = "0" ]; then
        echo -e "  ${YELLOW}⚠ Skipping invalid entry${NC}"
        return 0
    fi
    
    echo ""
    echo -e "${YELLOW}Processing: $chapter_name (Duration: $duration)${NC}"
    echo "Getting download link for chapter ID: $chapter_id"
    
    # Get download link
    local download_url=$(get_download_link "$chapter_id")
    
    if [ -z "$download_url" ] || [ "$download_url" = "null" ]; then
        echo -e "  ${RED}✗ Failed to get download link for: $chapter_name${NC}"
        return 1
    fi
    
    echo "  Download URL: $download_url"
    
    # Create safe filename
    local safe_filename=$(sanitize_filename "$chapter_name")
    local filename="${safe_filename}.mp3"
    
    # URL encode spaces in the download URL
    local encoded_url=$(echo "$download_url" | sed 's/ /%20/g')
    
    # Download the file
    echo "  Downloading: $filename"
    if curl -L -f \
        -H "User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36" \
        -H "Referer: https://freeaudiobooks.top/" \
        --progress-bar \
        -o "$filename" \
        "$encoded_url"; then
        echo -e "  ${GREEN}✓ Successfully downloaded: $filename${NC}"
        # Show file size
        local file_size=$(ls -lh "$filename" | awk '{print $5}')
        echo "  File size: $file_size"
        return 0
    else
        echo -e "  ${RED}✗ Failed to download: $filename${NC}"
        return 1
    fi
}

# Main execution
echo -e "${BLUE}Step 1: Extracting audiobook title...${NC}"
echo "Fetching page to extract title..."
AUDIOBOOK_TITLE=$(get_audiobook_title "$AUDIOBOOK_URL")
echo -e "Audiobook title: ${GREEN}$AUDIOBOOK_TITLE${NC}"

# Create directory for the audiobook
SAFE_TITLE=$(sanitize_filename "$AUDIOBOOK_TITLE")
AUDIOBOOK_DIR="${SAFE_TITLE// /_}"  # Replace spaces with underscores for directory
echo "Creating directory: $AUDIOBOOK_DIR"
mkdir -p "$AUDIOBOOK_DIR"
cd "$AUDIOBOOK_DIR"

echo ""
echo -e "${BLUE}Step 2: Extracting chapter information...${NC}"
echo "Extracting chapter data from webpage..."
CHAPTER_DATA=$(extract_chapter_data "$AUDIOBOOK_URL")

if [ -z "$CHAPTER_DATA" ]; then
    echo -e "${RED}Error: No chapter data found${NC}"
    exit 1
fi

# Convert chapter data to array
IFS=$'\n' read -d '' -r -a chapters <<< "$CHAPTER_DATA" || true

# Filter out empty entries
filtered_chapters=()
for chapter in "${chapters[@]}"; do
    if [[ "$chapter" =~ ^[0-9]+:.+:.+ ]] && [[ ! "$chapter" =~ ^0: ]]; then
        filtered_chapters+=("$chapter")
    fi
done

chapters=("${filtered_chapters[@]}")

echo -e "Found ${GREEN}${#chapters[@]}${NC} chapters to download"

if [ ${#chapters[@]} -eq 0 ]; then
    echo -e "${RED}Error: No valid chapters found${NC}"
    exit 1
fi

echo ""

# Display chapter list
echo -e "${YELLOW}Chapter list:${NC}"
for i in "${!chapters[@]}"; do
    IFS=':' read -r chapter_id chapter_name duration <<< "${chapters[$i]}"
    echo "  $((i+1)). $chapter_name (Duration: $duration)"
done

echo ""
echo -e "${YELLOW}Total estimated download size: ~$(( ${#chapters[@]} * 30 ))MB${NC}"
echo ""
read -p "Do you want to proceed with the download? (y/N): " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo -e "${YELLOW}Download cancelled.${NC}"
    exit 0
fi

echo ""
echo -e "${BLUE}Step 3: Starting downloads...${NC}"

# Download each chapter
successful=0
failed=0
start_time=$(date +%s)

for chapter_info in "${chapters[@]}"; do
    if download_file "$chapter_info"; then
        ((successful++))
    else
        ((failed++))
    fi
done

end_time=$(date +%s)
duration=$((end_time - start_time))

echo ""
echo "=========================================="
echo -e "${GREEN}Download complete!${NC}"
echo -e "Audiobook: ${YELLOW}$AUDIOBOOK_TITLE${NC}"
echo -e "Successfully downloaded: ${GREEN}$successful${NC} files"
echo -e "Failed to download: ${RED}$failed${NC} files"
echo "Time taken: $((duration / 60))m $((duration % 60))s"

# List downloaded files
echo ""
echo -e "${YELLOW}Downloaded files:${NC}"
if ls *.mp3 1> /dev/null 2>&1; then
    ls -lh *.mp3
    echo ""
    echo -e "${YELLOW}Total size:${NC}"
    du -sh *.mp3 | tail -1
    echo ""
    echo -e "Files saved in directory: ${BLUE}$(pwd)${NC}"
else
    echo -e "${RED}No MP3 files found${NC}"
fi

echo ""
echo -e "${GREEN}Done! Enjoy your audiobook: $AUDIOBOOK_TITLE${NC}"
