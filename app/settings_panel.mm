#import "settings_panel.h"

#include <iterator>

float Setting(NSString* key);

namespace {

// kPage starts a tab, kMenu is a choice with too many options for a bar.
enum class Kind { kPage, kSwitch, kSlider, kChoice, kMenu, kAction };

struct Option {
  NSString* title;
  float value;
};

struct Row {
  Kind kind;
  NSString* key;  // for kAction, what the page is asked to do
  NSString* title;
  NSString* note;
  float initial = 0;
  float low = 0;
  float high = 1;
  bool restart = false;
  bool metal_only = false;
  Option options[14] = {};
  // Whether the choice does anything with the other choices as they are, null for always.
  bool (*works)() = nullptr;
  bool in_game_only = false;
};

bool ScenesAreReduced() { return Setting(@"scene_height") < 720; }
bool PictureIsLarger() { return Setting(@"output_height") != 720; }
bool HasControls() { return Setting(@"show_controls") != 0; }
bool HasSwipe() { return HasControls() && Setting(@"swipe_look") != 0; }
bool HasGyro() { return HasControls() && Setting(@"gyro") != 0; }

const Row kRows[] = {
    {Kind::kPage, nil, @"ภาพ", nil, .metal_only = true},
    {Kind::kChoice, @"frame_limit", @"เฟรมเรต",
     @"60 ลื่นกว่าแต่ร้อนเร็ว ถ้าเครื่องไม่ไหวจะกลับไป 30 เองชั่วคราว ส่วน 24 กับ 20 ประหยัดแบต", 0,
     .metal_only = true, .options = {{@"20", 20}, {@"24", 24}, {@"30", 0}, {@"60", 60}}},
    {Kind::kChoice, @"scene_height", @"ความละเอียดฉาก",
     @"มีผลกับความลื่นมากที่สุด ยิ่งต่ำยิ่งลื่นและเย็น แต่ฉากเบลอขึ้น เมนูกับตัวหนังสือคมเท่าเดิม", 576,
     .restart = true, .metal_only = true,
     .options = {{@"448p", 448}, {@"512p", 512}, {@"576p", 576}, {@"640p", 640}, {@"720p", 720}}},
    {Kind::kSwitch, @"auto_scene", @"ลดความละเอียดเองตอนร้อน",
     @"เมื่อเฟรมตกเพราะเครื่องร้อน ฉากจะเบลอลงเล็กน้อยเพื่อให้ลื่น แล้วกลับมาคมเองเมื่อเย็น", 1,
     .metal_only = true, .works = ScenesAreReduced},
    {Kind::kChoice, @"output_height", @"ความละเอียดบนจอ",
     @"เกมวาดที่ 720p แล้วขยายเป็นขนาดนี้ก่อนขึ้นจอ สูงขึ้นขอบเนียนกว่า แต่ใช้แรงเพิ่ม", 720,
     .metal_only = true,
     .options = {{@"720p", 720}, {@"900p", 900}, {@"1080p", 1080}, {@"เต็มจอ", 0}}},
    {Kind::kChoice, @"scaler", @"วิธีขยายภาพ",
     @"Bicubic คมกว่าปกตินิดหน่อย MetalFX คมที่สุด เห็นผลเมื่อความละเอียดบนจอสูงกว่า 720p", 0,
     .metal_only = true, .options = {{@"ปกติ", 0}, {@"Bicubic", 2}, {@"MetalFX", 3}},
     .works = PictureIsLarger},
    {Kind::kSlider, @"sharpness", @"ความคม", @"เน้นขอบและรายละเอียด ช่วยได้มากเมื่อฉากต่ำกว่า 720p", 0,
     .metal_only = true},
    {Kind::kChoice, @"antialiasing", @"ลดรอยหยัก", @"ขอบวัตถุเรียบขึ้น แต่ภาพนุ่มลงเล็กน้อย", 0,
     .metal_only = true, .options = {{@"ปิด", 0}, {@"FXAA", 1}, {@"FXAA สูง", 2}}},
    {Kind::kChoice, @"anisotropic", @"พื้นผิวคมชัด", @"พื้นและกำแพงที่มองเฉียง ๆ จะไม่เบลอ 16x ชัดที่สุด", -1,
     .metal_only = true,
     .options = {{@"ตามเกม", -1}, {@"ปิด", 0}, {@"4x", 3}, {@"8x", 4}, {@"16x", 5}}},
    {Kind::kChoice, @"picture_size", @"ขนาดภาพบนจอ", @"ย่อภาพเกมให้เล็กลง เหลือขอบดำไว้วางนิ้ว ปุ่มอยู่ที่เดิม", 1,
     .metal_only = true,
     .options = {{@"60%", 0.6f}, {@"70%", 0.7f}, {@"80%", 0.8f}, {@"90%", 0.9f}, {@"100%", 1}}},
    {Kind::kChoice, @"fill", @"สัดส่วนภาพ", @"16:9 คือสัดส่วนจริงของเกม เต็มจอจะยืดภาพออกด้านข้าง", 0,
     .metal_only = true, .options = {{@"16:9", 0}, {@"ยืดเต็มจอ", 1}}},

    {Kind::kPage, nil, @"สี", nil, .metal_only = true},
    {Kind::kChoice, @"filter", @"ฟิลเตอร์", @"ภาพยนตร์คือเงาอมฟ้า แสงอมส้ม และตัดกันมากขึ้น", 0,
     .metal_only = true,
     .options = {{@"ปิด", 0}, {@"ภาพยนตร์", 1}, {@"ขาวดำ", 2}, {@"ซีเปีย", 3}}},
    {Kind::kSlider, @"brightness", @"ความสว่าง", @"ทำให้ทั้งภาพสว่างหรือมืดลง", 0, -0.2f, 0.2f,
     .metal_only = true},
    {Kind::kSlider, @"gamma", @"เปิดส่วนมืด", @"เพิ่มเพื่อให้เห็นในถ้ำและที่มืดชัดขึ้น โดยส่วนสว่างไม่จ้า", 1, 0.6f, 1.6f,
     .metal_only = true},
    {Kind::kSlider, @"contrast", @"คอนทราสต์", @"ความต่างของส่วนมืดกับส่วนสว่าง", 1, 0.7f, 1.4f,
     .metal_only = true},
    {Kind::kSlider, @"saturation", @"ความสดของสี", @"0% เป็นขาวดำ มากกว่า 100% สีจัดขึ้น", 1, 0, 2,
     .metal_only = true},
    {Kind::kSlider, @"warmth", @"โทนสี", @"ไปทางลบเย็นอมฟ้า ไปทางบวกอุ่นอมส้ม", 0, -1, 1,
     .metal_only = true},
    {Kind::kSlider, @"vignette", @"ขอบมืด", @"ขอบจอค่อย ๆ มืดลง ดึงสายตาไปกลางภาพ", 0, .metal_only = true},
    {Kind::kSlider, @"grain", @"เม็ดฟิล์ม", @"จุดละเอียดแบบฟิล์มหนัง ช่วยกลบภาพเบลอได้บ้าง", 0,
     .metal_only = true},
    {Kind::kSwitch, @"dither", @"ลดแถบสี", @"ท้องฟ้าและหมอกไล่สีเนียนขึ้น ไม่เป็นแถบ", 0, .metal_only = true},
    {Kind::kAction, @"colors", @"คืนสีเดิม", @"คืนทุกอย่างในหน้านี้เป็นแบบที่เกมทำมา", .metal_only = true,
     .options = {{@"คืนค่า", 0}}},

    {Kind::kPage, nil, @"ปุ่มบนจอ", nil},
    {Kind::kChoice, @"show_controls", @"แสดงปุ่ม", @"อัตโนมัติคือซ่อนเองเมื่อต่อจอยจริง", 2,
     .options = {{@"ปิด", 0}, {@"อัตโนมัติ", 2}, {@"เปิดตลอด", 1}}},
    {Kind::kSlider, @"opacity", @"ความชัดของปุ่ม", @"จางลงแล้วบังภาพน้อยลง", 1, 0.15f, 1, .works = HasControls},
    {Kind::kSlider, @"size", @"ขนาดปุ่ม", nil, 1, 0.7f, 1.4f, .works = HasControls},
    {Kind::kAction, @"layout", @"จัดตำแหน่งปุ่ม", @"ลากปุ่มไปวางที่ถนัด กดหยุดเกมก่อน เพราะเกมยังเดินอยู่",
     .options = {{@"จัดปุ่ม", 0}}, .works = HasControls, .in_game_only = true},
    {Kind::kSwitch, @"floating_stick", @"จอยซ้ายลอย", @"แตะตรงไหนของจอซ้ายก็ได้ จอยจะมาอยู่ใต้นิ้ว", 0,
     .works = HasControls},
    {Kind::kSwitch, @"push_sprint", @"ดันสุดเพื่อวิ่งเร็ว", @"ลากจอยซ้ายเลยขอบวงออกไป เท่ากับกด L3", 0,
     .works = HasControls},
    {Kind::kSwitch, @"toggle_aim", @"แตะ LT ค้างไว้เอง", @"แตะครั้งแรกเล็ง แตะอีกครั้งเลิกเล็ง ไม่ต้องกดค้าง", 0,
     .works = HasControls},
    {Kind::kSwitch, @"tap_haptics", @"สั่นเบา ๆ เมื่อกดปุ่ม", @"ให้รู้ว่ากดโดนโดยไม่ต้องมอง", 0,
     .works = HasControls},

    {Kind::kPage, nil, @"กล้องและจอย", nil},
    {Kind::kSwitch, @"swipe_look", @"ลากจอเพื่อหันกล้อง", @"ลากนิ้วบนที่ว่างด้านขวาของจอแทนจอยขวา", 0,
     .works = HasControls},
    {Kind::kSlider, @"swipe_speed", @"ความไวตอนลาก", nil, 1, 0.3f, 3, .works = HasSwipe},
    {Kind::kSlider, @"look_speed", @"ความไวจอยขวาบนจอ", @"ลดลงถ้ากล้องหันเร็วจนเล็งยาก", 1, 0.3f, 1.5f,
     .works = HasControls},
    {Kind::kChoice, @"gyro", @"เอียงเครื่องเพื่อเล็ง",
     @"หมุนเครื่องเล็กน้อยเพื่อเล็งละเอียด ตอนเล็งคือขณะกด LT บนจอ", 0,
     .options = {{@"ปิด", 0}, {@"ตอนเล็ง", 1}, {@"ตลอด", 2}}, .works = HasControls},
    {Kind::kSlider, @"gyro_speed", @"ความไวตอนเอียง", nil, 1, 0.3f, 3, .works = HasGyro},
    {Kind::kSwitch, @"invert_y", @"กลับแกนตั้ง", @"ดันขึ้นมองลง เฉพาะปุ่มบนจอ จอยจริงตั้งในเมนูของเกม", 0,
     .works = HasControls},
    {Kind::kSwitch, @"invert_x", @"กลับแกนนอน", @"ดันซ้ายหันขวา เฉพาะปุ่มบนจอ", 0, .works = HasControls},
    {Kind::kChoice, @"vibration", @"การสั่นของเกม", @"เกมสั่นตอนยิง ตก หรือโดนโจมตี", 2,
     .options = {{@"ปิด", 0}, {@"จอยจริง", 1}, {@"จอยและ iPhone", 2}}},
    {Kind::kSlider, @"left_deadzone", @"ระยะเผื่อจอยซ้าย", @"เพิ่มเมื่อจอยเก่าทำให้ตัวละครเดินเอง", 0, 0, 0.4f},
    {Kind::kSlider, @"right_deadzone", @"ระยะเผื่อจอยขวา", @"เพิ่มเมื่อจอยเก่าทำให้กล้องไหลเอง", 0, 0, 0.4f},

    {Kind::kPage, nil, @"เสียง", nil},
    {Kind::kSlider, @"volume", @"ระดับเสียง", @"เกิน 100% ดังกว่าที่เกมทำมา เสียงดังมากอาจแตก", 1, 0, 2},
    {Kind::kSwitch, @"mute", @"ปิดเสียงเกม", nil, 0},
    {Kind::kChoice, @"audio_session", @"เล่นร่วมกับแอปอื่น",
     @"เบาแอปอื่นคือเพลงเล่นต่อได้แต่เบาลง เฉพาะเกมจะหยุดเพลง ตามสวิตช์คือเงียบเมื่อเปิดโหมดเงียบ", 0,
     .restart = true, .options = {{@"เบาแอปอื่น", 0}, {@"เฉพาะเกม", 1}, {@"ตามสวิตช์เงียบ", 2}}},
    {Kind::kChoice, @"audio_buffer", @"เสียงสำรอง",
     @"สั้นแล้วเสียงตรงภาพกว่า ถ้าเสียงขาดหรือสะดุดให้เลือกยาว", 8, .restart = true,
     .options = {{@"สั้น", 4}, {@"ปกติ", 8}, {@"ยาว", 16}}},

    {Kind::kPage, nil, @"ทั่วไป", nil},
    {Kind::kMenu, @"language", @"ภาษาของเกม",
     @"ใช้ได้เฉพาะภาษาที่มีในแผ่นของคุณ ถ้าเกมเปิดไม่ขึ้นให้กลับมาเลือก English", 1, .restart = true,
     .options = {{@"English", 1},
                 {@"Français", 4},
                 {@"Deutsch", 3},
                 {@"Español", 5},
                 {@"Italiano", 6},
                 {@"Português", 9},
                 {@"Русский", 12},
                 {@"Polski", 11},
                 {@"Nederlands", 16},
                 {@"日本語", 2},
                 {@"한국어", 7},
                 {@"繁體中文", 8}}},
    {Kind::kChoice, @"status_line", @"ข้อมูลบนจอ", @"ทั่วไปมี FPS แบต และความร้อน ละเอียดมี GPU กับหน่วยความจำด้วย", 2,
     .options = {{@"ปิด", 0}, {@"FPS", 1}, {@"ทั่วไป", 2}, {@"ละเอียด", 3}}},
    {Kind::kSwitch, @"keep_awake", @"จอไม่ดับเอง", @"สำหรับตอนเล่นด้วยจอยหรือดูคัตซีนโดยไม่แตะจอ", 1},
    {Kind::kSwitch, @"show_launcher", @"แสดงหน้านี้ก่อนเข้าเกม", @"ปิดแล้วเข้าเกมทันที เปิดกลับได้จากเฟืองในเกม", 1},
    {Kind::kAction, @"backup", @"สำรองเซฟ", @"รวมเซฟเป็นไฟล์ zip ไว้เก็บใน Files หรือส่งออก ควรทำก่อนลงแอปใหม่",
     .options = {{@"สำรอง", 0}}},
    {Kind::kSwitch, @"log_file", @"เขียนไฟล์ log",
     @"ปิดไว้ประหยัดพื้นที่ เปิดเฉพาะตอนจะเก็บ log ไปหาสาเหตุปัญหา แล้วปิดกลับ", 0, .restart = true},
    {Kind::kAction, @"log", @"ส่งไฟล์ log", @"ต้องเปิด \"เขียนไฟล์ log\" ก่อน เล่นให้เจอปัญหา แล้วค่อยส่ง",
     .options = {{@"ส่ง", 0}}},
    {Kind::kAction, @"reset", @"คืนค่าเริ่มต้นทั้งหมด", @"คืนทุกหน้า ยกเว้นตำแหน่งปุ่ม เซฟไม่หาย",
     .options = {{@"คืนค่า", 0}}},

    {Kind::kPage, nil, @"ขั้นสูง", nil, .metal_only = true},
    {Kind::kSwitch, @"background_shaders", @"เตรียมเอฟเฟกต์เบื้องหลัง",
     @"กระตุกน้อยลงเมื่อเข้าฉากใหม่ แต่บางอย่างอาจโผล่ช้าเสี้ยววินาที", 1, .restart = true, .metal_only = true},
    {Kind::kSwitch, @"prebuild_shaders", @"เตรียมเอฟเฟกต์เก่าตอนเปิดเกม",
     @"ฉากที่เคยเข้าจะลื่นตั้งแต่แรก ปิดแล้วช่วงเปิดเกมทำงานน้อยลง", 1, .restart = true, .metal_only = true},
    {Kind::kSwitch, @"precise_pixels", @"คำนวณผิวภาพละเอียด",
     @"หนักและร้อนขึ้น เปิดเฉพาะเมื่อผิวภาพมีจุดหรือลายแปลก", 0, .restart = true, .metal_only = true},
    {Kind::kChoice, @"sync", @"การรอ GPU", @"แบบใหม่ลื่นที่สุด ถ้าภาพผิดปกติหรือกะพริบให้ลองอีกสองแบบ", 0,
     .metal_only = true, .options = {{@"ใหม่", 0}, {@"แบบเดิม", 2}, {@"กันกะพริบ", 1}}},
    {Kind::kSwitch, @"vulkan", @"ใช้ Vulkan แทน Metal",
     @"ช้ากว่ามาก และตัวเลือกหน้าภาพกับสีไม่มีผล ใช้เมื่อ Metal เปิดไม่ขึ้นเท่านั้น", 0, .restart = true,
     .metal_only = true},
};

NSString* const kColorKeys[] = {@"filter",   @"brightness", @"gamma", @"contrast", @"saturation",
                                @"warmth",   @"vignette",   @"grain", @"dither"};

struct Preset {
  NSString* name;
  float frame_limit, scene_height, output_height, scaler, sharpness, antialiasing, anisotropic;
};
const Preset kPresets[] = {
    {@"ประหยัดแบต", 24, 512, 720, 0, 0, 0, 0},
    {@"ลื่น 30", 0, 576, 720, 0, 0, 0, -1},
    {@"ลื่น 60", 60, 512, 720, 0, 0.4f, 0, -1},
    {@"คมชัด", 0, 720, 1080, 3, 0.3f, 1, 5},
};

void Save(NSString* key, float value) {
  [NSUserDefaults.standardUserDefaults setObject:@(value) forKey:key];
}

// The value beside a slider, in percent. Those that go below zero have a sign.
NSString* Percent(const Row& row, float value) {
  const long percent = lround(value * 100);
  return row.low < 0 && percent ? [NSString stringWithFormat:@"%+ld%%", percent]
                     : [NSString stringWithFormat:@"%ld%%", percent];
}

UILabel* Label(NSString* text, UIFont* font, CGFloat alpha) {
  UILabel* label = [UILabel new];
  label.text = text;
  label.font = font;
  label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
  label.numberOfLines = 0;
  return label;
}

}  // namespace

float Setting(NSString* key) {
  if (NSNumber* saved = [NSUserDefaults.standardUserDefaults objectForKey:key]) {
    return saved.floatValue;
  }
  for (const Row& row : kRows) {
    if ([row.key isEqualToString:key]) {
      return row.initial;
    }
  }
  return 0;
}

NSArray<NSString*>* PresetNames() {
  NSMutableArray* names = [NSMutableArray array];
  for (const Preset& preset : kPresets) {
    [names addObject:preset.name];
  }
  return names;
}

void ApplyPreset(NSInteger index) {
  const Preset& preset = kPresets[index];
  Save(@"frame_limit", preset.frame_limit);
  Save(@"scene_height", preset.scene_height);
  Save(@"output_height", preset.output_height);
  Save(@"scaler", preset.scaler);
  Save(@"sharpness", preset.sharpness);
  Save(@"antialiasing", preset.antialiasing);
  Save(@"anisotropic", preset.anisotropic);
}

NSInteger CurrentPreset() {
  for (size_t i = 0; i < std::size(kPresets); ++i) {
    const Preset& preset = kPresets[i];
    if (Setting(@"frame_limit") == preset.frame_limit &&
        Setting(@"scene_height") == preset.scene_height &&
        Setting(@"output_height") == preset.output_height && Setting(@"scaler") == preset.scaler &&
        Setting(@"sharpness") == preset.sharpness &&
        Setting(@"antialiasing") == preset.antialiasing &&
        Setting(@"anisotropic") == preset.anisotropic) {
      return static_cast<NSInteger>(i);
    }
  }
  return NSNotFound;
}

void ResetPlayerSettings() {
  for (const Row& row : kRows) {
    if (row.key && row.kind != Kind::kAction) {
      [NSUserDefaults.standardUserDefaults removeObjectForKey:row.key];
    }
  }
}

static void Share(NSURL* file, UIView* from) {
  UIActivityViewController* sheet = [[UIActivityViewController alloc] initWithActivityItems:@[ file ]
                                                                      applicationActivities:nil];
  sheet.popoverPresentationController.sourceView = from;
  UIViewController* page = from.window.rootViewController;
  while (page.presentedViewController) {
    page = page.presentedViewController;
  }
  [page presentViewController:sheet animated:YES completion:nil];
}

BOOL ShareNewestLog(NSString* documents, UIView* from) {
  NSFileManager* files = NSFileManager.defaultManager;
  NSURL* newest = nil;
  NSDate* newest_date = NSDate.distantPast;
  NSURL* folder = [NSURL fileURLWithPath:[documents stringByAppendingPathComponent:@"logs"]];
  for (NSURL* file in [files contentsOfDirectoryAtURL:folder
                           includingPropertiesForKeys:@[ NSURLContentModificationDateKey ]
                                              options:0
                                                error:nil]) {
    NSDate* date = nil;
    [file getResourceValue:&date forKey:NSURLContentModificationDateKey error:nil];
    if (date && [date compare:newest_date] == NSOrderedDescending) {
      newest = file;
      newest_date = date;
    }
  }
  if (!newest) {
    return NO;
  }
  // The log goes on while it is shared, so a copy is.
  NSURL* copy = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
      URLByAppendingPathComponent:newest.lastPathComponent];
  [files removeItemAtURL:copy error:nil];
  if (![files copyItemAtURL:newest toURL:copy error:nil]) {
    copy = newest;
  }
  Share(copy, from);
  return YES;
}

BOOL ShareSaves(NSString* documents, UIView* from) {
  NSFileManager* files = NSFileManager.defaultManager;
  NSURL* user = [NSURL fileURLWithPath:[documents stringByAppendingPathComponent:@"user"]];
  NSURL* temporary = [NSURL fileURLWithPath:NSTemporaryDirectory()];
  NSURL* folder = [temporary URLByAppendingPathComponent:@"rise-save"];
  [files removeItemAtURL:folder error:nil];
  [files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
  BOOL any = NO;
  for (NSURL* item in [files contentsOfDirectoryAtURL:user
                           includingPropertiesForKeys:nil
                                              options:0
                                                error:nil]) {
    // The cache is large, and made again.
    if ([item.lastPathComponent isEqualToString:@"cache"]) {
      continue;
    }
    if (![files copyItemAtURL:item
                        toURL:[folder URLByAppendingPathComponent:item.lastPathComponent]
                        error:nil]) {
      return NO;
    }
    any = YES;
  }
  if (!any) {
    return NO;
  }
  // Reading a folder "for uploading" gives a zip of it.
  __block NSURL* zip = nil;
  [[[NSFileCoordinator alloc] initWithFilePresenter:nil]
      coordinateReadingItemAtURL:folder
                         options:NSFileCoordinatorReadingForUploading
                           error:nil
                      byAccessor:^(NSURL* made) {
                        NSDateFormatter* format = [NSDateFormatter new];
                        format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
                        format.dateFormat = @"yyyy-MM-dd-HHmm";
                        NSURL* kept = [temporary
                            URLByAppendingPathComponent:
                                [NSString stringWithFormat:@"rise-save-%@.zip",
                                                           [format stringFromDate:NSDate.date]]];
                        [files removeItemAtURL:kept error:nil];
                        if ([files moveItemAtURL:made toURL:kept error:nil] ||
                            [files copyItemAtURL:made toURL:kept error:nil]) {
                          zip = kept;
                        }
                      }];
  [files removeItemAtURL:folder error:nil];
  if (!zip) {
    return NO;
  }
  Share(zip, from);
  return YES;
}

// A capsule with the options side by side, the chosen one filled.
@interface OptionBar : UIControl
@property(nonatomic) NSInteger index;
- (instancetype)initWithTitles:(NSArray<NSString*>*)titles;
@end

@implementation OptionBar {
  UIView* _mark;
  NSMutableArray<UILabel*>* _labels;
  NSMutableArray<NSNumber*>* _widths;
  CGFloat _total;
}

- (instancetype)initWithTitles:(NSArray<NSString*>*)titles {
  if ((self = [super initWithFrame:CGRectZero])) {
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _mark = [UIView new];
    _mark.backgroundColor = AccentColor();
    _mark.userInteractionEnabled = NO;
    [self addSubview:_mark];
    _labels = [NSMutableArray array];
    _widths = [NSMutableArray array];
    UIFont* font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    for (NSString* title in titles) {
      UILabel* label = Label(title, font, 1);
      label.numberOfLines = 1;
      label.textAlignment = NSTextAlignmentCenter;
      label.adjustsFontSizeToFitWidth = YES;
      label.minimumScaleFactor = 0.6;
      [self addSubview:label];
      [_labels addObject:label];
      const CGFloat width = MAX(44, ceil([title sizeWithAttributes:@{NSFontAttributeName : font}].width) + 18);
      [_widths addObject:@(width)];
      _total += width;
    }
    self.isAccessibilityElement = NO;
  }
  return self;
}

- (CGSize)intrinsicContentSize {
  return CGSizeMake(_total + 6, 36);
}

- (void)setIndex:(NSInteger)index {
  _index = index;
  [self setNeedsLayout];
}

- (void)layoutSubviews {
  [super layoutSubviews];
  self.layer.cornerRadius = self.bounds.size.height / 2;
  const CGFloat scale = (self.bounds.size.width - 6) / _total;
  const CGFloat height = self.bounds.size.height - 6;
  CGFloat x = 3;
  _mark.hidden = YES;
  for (NSUInteger i = 0; i < _labels.count; ++i) {
    const CGRect frame = CGRectMake(x, 3, _widths[i].doubleValue * scale, height);
    _labels[i].frame = frame;
    const bool chosen = static_cast<NSInteger>(i) == _index;
    _labels[i].textColor =
        chosen ? InkColor() : [UIColor colorWithWhite:1 alpha:0.85];
    if (chosen) {
      _mark.hidden = NO;
      _mark.frame = frame;
      _mark.layer.cornerRadius = height / 2;
    }
    x += frame.size.width;
  }
}

- (void)endTrackingWithTouch:(UITouch*)touch withEvent:(UIEvent*)event {
  [super endTrackingWithTouch:touch withEvent:event];
  const CGPoint at = [touch locationInView:self];
  if (!CGRectContainsPoint(CGRectInset(self.bounds, 0, -12), at)) {
    return;
  }
  for (NSUInteger i = 0; i < _labels.count; ++i) {
    if (at.x < CGRectGetMaxX(_labels[i].frame) || i + 1 == _labels.count) {
      self.index = static_cast<NSInteger>(i);
      [self sendActionsForControlEvents:UIControlEventValueChanged];
      return;
    }
  }
}
@end

@implementation SettingsList {
  NSMutableArray<UIControl*>* _choices;
  // The lines by the tag of their choice, and the numbers beside the sliders.
  NSMutableDictionary<NSNumber*, UIView*>* _lines;
  NSMutableDictionary<NSNumber*, UILabel*>* _numbers;
  NSMutableDictionary<NSNumber*, NSNumber*>* _pageOf;
  NSMutableArray<NSString*>* _pages;
  OptionBar* _bar;
}

- (instancetype)initWithMetal:(BOOL)metal inGame:(BOOL)inGame {
  if ((self = [super initWithFrame:CGRectZero])) {
    self.axis = UILayoutConstraintAxisVertical;
    self.spacing = 16;
    _choices = [NSMutableArray array];
    _lines = [NSMutableDictionary dictionary];
    _numbers = [NSMutableDictionary dictionary];
    _pageOf = [NSMutableDictionary dictionary];
    _pages = [NSMutableArray array];
    for (NSUInteger i = 0; i < std::size(kRows); ++i) {
      const Row& row = kRows[i];
      if ((row.metal_only && !metal) || (row.in_game_only && !inGame)) {
        continue;
      }
      if (row.kind == Kind::kPage) {
        [_pages addObject:row.title];
        continue;
      }
      UIControl* choice = [self choiceFor:row];
      choice.tag = static_cast<NSInteger>(i);
      if (row.kind == Kind::kAction) {
        [choice addTarget:self action:@selector(act:) forControlEvents:UIControlEventTouchUpInside];
      } else if (row.kind != Kind::kMenu) {
        [choice addTarget:self action:@selector(set:) forControlEvents:UIControlEventValueChanged];
      }
      [_choices addObject:choice];

      NSString* title = row.restart && inGame ? [row.title stringByAppendingString:@" *"] : row.title;
      choice.accessibilityLabel = title;
      UIStackView* text = [[UIStackView alloc]
          initWithArrangedSubviews:@[ Label(title, [UIFont boldSystemFontOfSize:15], 1) ]];
      text.axis = UILayoutConstraintAxisVertical;
      text.spacing = 2;
      if (row.note) {
        [text addArrangedSubview:Label(row.note, [UIFont systemFontOfSize:12], 0.7)];
      }
      UIStackView* line = [[UIStackView alloc] initWithArrangedSubviews:@[ text ]];
      line.alignment = UIStackViewAlignmentCenter;
      line.spacing = 12;
      if (row.kind == Kind::kSlider) {
        UILabel* number =
            Label(nil, [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium], 0.9);
        number.textAlignment = NSTextAlignmentRight;
        [number.widthAnchor constraintEqualToConstant:48].active = YES;
        [line addArrangedSubview:number];
        _numbers[@(i)] = number;
      }
      [line addArrangedSubview:choice];
      [text setContentHuggingPriority:UILayoutPriorityDefaultLow
                              forAxis:UILayoutConstraintAxisHorizontal];
      [choice setContentHuggingPriority:UILayoutPriorityRequired
                                forAxis:UILayoutConstraintAxisHorizontal];
      [choice setContentCompressionResistancePriority:UILayoutPriorityRequired
                                              forAxis:UILayoutConstraintAxisHorizontal];
      [self addArrangedSubview:line];
      _lines[@(i)] = line;
      _pageOf[@(i)] = @(_pages.count - 1);
    }
    _bar = [[OptionBar alloc] initWithTitles:_pages];
    [_bar addTarget:self action:@selector(turn) forControlEvents:UIControlEventValueChanged];
    [self reload];
    [self showPage:0];
  }
  return self;
}

- (UIControl*)choiceFor:(const Row&)row {
  switch (row.kind) {
    case Kind::kSwitch: {
      UISwitch* toggle = [UISwitch new];
      toggle.onTintColor = [UIColor colorWithRed:0.24 green:0.62 blue:0.83 alpha:1];
      // The track of one that is off can't be seen on the dark otherwise.
      toggle.backgroundColor = [UIColor colorWithWhite:1 alpha:0.16];
      toggle.layer.cornerRadius = toggle.intrinsicContentSize.height / 2;
      return toggle;
    }
    case Kind::kSlider: {
      UISlider* slider = [UISlider new];
      slider.minimumValue = row.low;
      slider.maximumValue = row.high;
      slider.minimumTrackTintColor = AccentColor();
      slider.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.18];
      [slider.widthAnchor constraintEqualToConstant:180].active = YES;
      return slider;
    }
    case Kind::kMenu:
    case Kind::kAction: {
      UIButtonConfiguration* look = [UIButtonConfiguration grayButtonConfiguration];
      look.baseForegroundColor = AccentColor();
      look.background.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
      look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
      look.contentInsets = NSDirectionalEdgeInsetsMake(8, 18, 8, 18);
      look.title = row.options[0].title;
      UIButton* button = [UIButton buttonWithConfiguration:look primaryAction:nil];
      button.showsMenuAsPrimaryAction = row.kind == Kind::kMenu;
      return button;
    }
    default: {
      NSMutableArray* titles = [NSMutableArray array];
      for (const Option& option : row.options) {
        if (option.title) {
          [titles addObject:option.title];
        }
      }
      return [[OptionBar alloc] initWithTitles:titles];
    }
  }
}

- (UIControl*)pageBar {
  return _bar;
}

- (void)turn {
  [self showPage:_bar.index];
  if (self.turned) {
    self.turned();
  }
}

- (void)showPage:(NSInteger)page {
  _bar.index = page;
  for (NSNumber* tag in _lines) {
    _lines[tag].hidden = _pageOf[tag].integerValue != page;
  }
}

- (void)reload {
  for (UIControl* choice in _choices) {
    const Row& row = kRows[choice.tag];
    const float value = Setting(row.key);
    NSInteger index = 0;
    for (NSUInteger i = 0; i < std::size(row.options); ++i) {
      if (row.options[i].title && row.options[i].value == value) {
        index = static_cast<NSInteger>(i);
      }
    }
    switch (row.kind) {
      case Kind::kSwitch:
        static_cast<UISwitch*>(choice).on = value != 0;
        break;
      case Kind::kSlider:
        static_cast<UISlider*>(choice).value = value;
        break;
      case Kind::kChoice:
        static_cast<OptionBar*>(choice).index = index;
        break;
      case Kind::kMenu:
        [self showMenu:static_cast<UIButton*>(choice) index:index];
        break;
      default:
        break;
    }
  }
  [self showEffects];
}

- (void)showMenu:(UIButton*)button index:(NSInteger)index {
  const Row& row = kRows[button.tag];
  UIButtonConfiguration* look = button.configuration;
  look.title = row.options[index].title;
  button.configuration = look;
  NSMutableArray* items = [NSMutableArray array];
  __weak SettingsList* weakSelf = self;
  const NSInteger tag = button.tag;
  for (NSUInteger i = 0; i < std::size(row.options); ++i) {
    if (!row.options[i].title) {
      continue;
    }
    UIAction* item = [UIAction actionWithTitle:row.options[i].title
                                         image:nil
                                    identifier:nil
                                       handler:^(UIAction*) {
                                         [weakSelf save:kRows[tag].options[i].value tag:tag];
                                         [weakSelf reload];
                                       }];
    item.state = static_cast<NSInteger>(i) == index ? UIMenuElementStateOn : UIMenuElementStateOff;
    [items addObject:item];
  }
  button.menu = [UIMenu menuWithTitle:@"" children:items];
}

// The numbers beside the sliders, and a pale line where a choice does nothing now.
- (void)showEffects {
  for (UIControl* choice in _choices) {
    const Row& row = kRows[choice.tag];
    const bool works = !row.works || row.works();
    choice.enabled = works;
    choice.userInteractionEnabled = works;
    _lines[@(choice.tag)].alpha = works ? 1 : 0.4;
    if (row.kind == Kind::kSlider) {
      _numbers[@(choice.tag)].text = Percent(row, static_cast<UISlider*>(choice).value);
    }
  }
}

- (void)set:(UIControl*)choice {
  const Row& row = kRows[choice.tag];
  float value = 0;
  if (row.kind == Kind::kSwitch) {
    value = static_cast<UISwitch*>(choice).on ? 1 : 0;
  } else if (row.kind == Kind::kSlider) {
    // Easy to put back on the value it had.
    value = static_cast<UISlider*>(choice).value;
    if (fabsf(value - row.initial) < (row.high - row.low) * 0.03f) {
      value = row.initial;
      static_cast<UISlider*>(choice).value = value;
    }
  } else {
    value = row.options[static_cast<OptionBar*>(choice).index].value;
  }
  [self save:value tag:choice.tag];
}

- (void)save:(float)value tag:(NSInteger)tag {
  Save(kRows[tag].key, value);
  [self showEffects];
  if (self.chosen) {
    self.chosen(kRows[tag].restart);
  }
}

- (void)act:(UIButton*)button {
  NSString* key = kRows[button.tag].key;
  if ([key isEqualToString:@"colors"] || [key isEqualToString:@"reset"]) {
    if ([key isEqualToString:@"reset"]) {
      ResetPlayerSettings();
    } else {
      for (NSString* color : kColorKeys) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:color];
      }
    }
    [self reload];
    if (self.chosen) {
      self.chosen(NO);
    }
    return;
  }
  NSString* documents =
      NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
  BOOL done = YES;
  if ([key isEqualToString:@"backup"]) {
    done = ShareSaves(documents, button);
  } else if ([key isEqualToString:@"log"]) {
    done = ShareNewestLog(documents, button);
  } else if (self.asked) {
    self.asked(key);
  }
  if (!done) {
    UIButtonConfiguration* look = button.configuration;
    look.title = @"ยังไม่มี";
    button.configuration = look;
  }
}
@end

@implementation SettingsPanel {
  UIView* _box;
  Backdrop* _backdrop;
  UIStackView* _head;
  UIScrollView* _scroll;
  SettingsList* _list;
  UILabel* _note;
}

- (instancetype)initWithFrame:(CGRect)frame metal:(BOOL)metal {
  if ((self = [super initWithFrame:frame])) {
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    // The game stays visible beside it, to see what a choice does.
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.15];
    self.multipleTouchEnabled = YES;

    _box = [UIView new];
    _box.layer.cornerRadius = 20;
    _box.layer.borderWidth = 1;
    _box.layer.borderColor = [AccentColor() colorWithAlphaComponent:0.35].CGColor;
    _box.clipsToBounds = YES;
    [self addSubview:_box];
    _backdrop = [[Backdrop alloc] initWithShade:0.72];
    _backdrop.alpha = 0.94;
    [_box addSubview:_backdrop];
    _scroll = [UIScrollView new];
    _scroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    [_box addSubview:_scroll];
    _list = [[SettingsList alloc] initWithMetal:metal inGame:YES];
    [_scroll addSubview:_list];

    _note = Label(@"* มีผลเมื่อเปิดเกมใหม่", [UIFont systemFontOfSize:13], 0.75);
    UIButton* close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"ปิด" forState:UIControlStateNormal];
    close.tintColor = AccentColor();
    close.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [close.widthAnchor constraintEqualToConstant:52].active = YES;
    UILabel* title = Label(@"ตั้งค่า", [UIFont boldSystemFontOfSize:20], 1);
    _note.textAlignment = NSTextAlignmentRight;
    _head = [[UIStackView alloc] initWithArrangedSubviews:@[ title, _note, close ]];
    _head.alignment = UIStackViewAlignmentCenter;
    _head.spacing = 12;
    [title setContentHuggingPriority:UILayoutPriorityRequired
                             forAxis:UILayoutConstraintAxisHorizontal];
    [_box addSubview:_head];
    [_box addSubview:_list.pageBar];

    __weak SettingsPanel* weakSelf = self;
    _list.chosen = ^(BOOL restart) {
      [weakSelf chosen:restart];
    };
    _list.turned = ^{
      [weakSelf turned];
    };
    _list.asked = ^(NSString*) {
      SettingsPanel* panel = weakSelf;
      void (^arrange)(void) = panel.arrange;
      [panel close];
      if (arrange) {
        arrange();
      }
    };
  }
  return self;
}

- (void)chosen:(BOOL)restart {
  if (restart) {
    _note.textColor = AccentColor();
  } else if (self.changed) {
    self.changed();
  }
}

- (void)showPage:(NSInteger)page {
  [_list showPage:page];
  [self turned];
}

- (void)turned {
  _scroll.contentOffset = CGPointZero;
  [self setNeedsLayout];
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGRect area = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
  const CGFloat width = MIN(area.size.width - 24, 660);
  const CGFloat inner = width - 36;
  const CGFloat box = area.size.height - 12;
  _box.frame = CGRectMake(CGRectGetMidX(area) - width / 2, CGRectGetMidY(area) - box / 2, width, box);
  _backdrop.frame = _box.bounds;
  _head.frame = CGRectMake(18, 8, inner, 40);
  _list.pageBar.frame = CGRectMake(18, 52, inner, 36);
  _scroll.frame = CGRectMake(0, 96, width, box - 96);
  const CGFloat height =
      [_list systemLayoutSizeFittingSize:CGSizeMake(inner, 0)
           withHorizontalFittingPriority:UILayoutPriorityRequired
                 verticalFittingPriority:UILayoutPriorityFittingSizeLevel]
          .height;
  _list.frame = CGRectMake(18, 8, inner, height);
  _scroll.contentSize = CGSizeMake(width, height + 28);
}

- (void)close {
  [self removeFromSuperview];
}
@end
