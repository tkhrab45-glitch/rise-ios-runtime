// Finds the game in the app's folder: a disc image, or the folder with its files.
#pragma once

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <set>
#include <string>
#include <utility>
#include <vector>

enum class GameState { kReady, kMissing, kIncomplete, kNotADisc };

struct GameSource {
  std::string path;
  GameState state = GameState::kMissing;
  bool image = false;
};

// Reads the list of files of an Xbox 360 disc image. Ready when default.xex is in it and the image
// is long enough for every file, so a copy that stopped halfway is noticed before the game starts.
inline GameState CheckDiscImage(const std::string& path) {
  struct File {
    int handle;
    ~File() {
      if (handle >= 0) {
        close(handle);
      }
    }
  } file{open(path.c_str(), O_RDONLY)};
  struct stat info{};
  if (file.handle < 0 || fstat(file.handle, &info) != 0) {
    return GameState::kMissing;
  }
  const uint64_t size = static_cast<uint64_t>(info.st_size);
  const auto read = [&](uint64_t offset, void* bytes, size_t count) {
    return pread(file.handle, bytes, count, static_cast<off_t>(offset)) ==
           static_cast<ssize_t>(count);
  };
  constexpr uint64_t kSector = 2048;
  constexpr char kMagic[] = "MICROSOFT*XBOX*MEDIA";
  uint8_t volume[28];
  uint64_t start = UINT64_MAX;
  for (const uint64_t offset : {0x0ull, 0xFB20ull, 0x20600ull, 0x2080000ull, 0xFD90000ull}) {
    if (read(offset + 32 * kSector, volume, sizeof(volume)) &&
        std::memcmp(volume, kMagic, sizeof(kMagic) - 1) == 0) {
      start = offset;
      break;
    }
  }
  if (start == UINT64_MAX) {
    return GameState::kNotADisc;
  }
  uint32_t root[2];
  std::memcpy(root, volume + 20, sizeof(root));
  std::vector<std::pair<uint64_t, uint32_t>> folders{{start + root[0] * kSector, root[1]}};
  std::set<uint64_t> seen;
  bool has_program = false;
  for (size_t i = 0; i < folders.size(); ++i) {
    const auto [offset, length] = folders[i];
    if (length > 32u << 20 || !seen.insert(offset).second) {
      return GameState::kNotADisc;
    }
    std::vector<uint8_t> table((length + kSector - 1) / kSector * kSector);
    if (!read(offset, table.data(), table.size())) {
      return GameState::kIncomplete;
    }
    std::vector<uint32_t> open_entries{0};
    std::set<uint32_t> done;
    while (!open_entries.empty()) {
      const uint32_t at = open_entries.back();
      open_entries.pop_back();
      if (at + 14ull > table.size() || !done.insert(at).second) {
        return GameState::kNotADisc;
      }
      uint16_t next[2];
      uint32_t place[2];
      std::memcpy(next, &table[at], sizeof(next));
      std::memcpy(place, &table[at + 4], sizeof(place));
      const size_t name_length = table[at + 13];
      if (at + 14 + name_length > table.size()) {
        return GameState::kNotADisc;
      }
      const uint64_t data = start + place[0] * kSector;
      if (table[at + 12] & 0x10) {
        if (place[1]) {
          folders.emplace_back(data, place[1]);
        }
      } else if (data + place[1] > size) {
        return GameState::kIncomplete;
      } else if (i == 0) {
        std::string name(reinterpret_cast<const char*>(&table[at + 14]), name_length);
        std::transform(name.begin(), name.end(), name.begin(),
                       [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        has_program = has_program || name == "default.xex";
      }
      for (const uint16_t entry : next) {
        if (entry) {
          open_entries.push_back(entry * 4u);
        }
      }
    }
  }
  return has_program ? GameState::kReady : GameState::kNotADisc;
}

// Rom.img comes first, then any other .img or .iso, then the folder rottr-game. An image that
// cannot be used is only reported when the folder is not there either.
inline GameSource FindGame(const std::string& documents) {
  namespace fs = std::filesystem;
  std::vector<std::pair<int, std::string>> images;
  std::error_code error;
  for (fs::directory_iterator it(documents, error), end; !error && it != end; it.increment(error)) {
    std::string name = it->path().filename().string();
    std::transform(name.begin(), name.end(), name.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    std::error_code ignored;
    if (name.size() > 4 && name[0] != '.' && (name.ends_with(".img") || name.ends_with(".iso")) &&
        it->is_regular_file(ignored)) {
      images.emplace_back(name == "rom.img" ? 0 : 1, it->path().string());
    }
  }
  std::sort(images.begin(), images.end());
  GameSource bad;
  for (const auto& [order, path] : images) {
    const GameState state = CheckDiscImage(path);
    if (state == GameState::kReady) {
      return {path, state, true};
    }
    if (bad.path.empty()) {
      bad = {path, state, true};
    }
  }
  const std::string folder = documents + "/rottr-game";
  if (fs::exists(folder + "/default.xex", error)) {
    return {folder, GameState::kReady, false};
  }
  return bad.path.empty() ? GameSource{folder, GameState::kMissing, false} : bad;
}
