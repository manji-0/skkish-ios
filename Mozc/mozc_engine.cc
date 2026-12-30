#include "skkish/mozc_engine.h"

#include <cstdint>
#include <memory>
#include <string>
#include <utility>
#include <vector>

#include "base/system_util.h"
#include "base/util.h"
#include "composer/composer.h"
#include "composer/table.h"
#include "config/character_form_manager.h"
#include "config/config_handler.h"
#include "converter/candidate.h"
#include "converter/converter_interface.h"
#include "converter/segments.h"
#include "data_manager/data_manager.h"
#include "engine/engine.h"
#include "protocol/commands.pb.h"
#include "protocol/config.pb.h"
#include "request/conversion_request.h"

namespace {

mozc::commands::Request MakeRequest() {
  mozc::commands::Request request;
  // 文全体の候補と、先頭の文節だけの候補を1つの一覧で得る。
  request.set_mixed_conversion(true);
  request.set_zero_query_suggestion(true);
  request.set_auto_partial_suggestion(true);
  request.set_kana_modifier_insensitive_conversion(false);
  return request;
}

mozc::config::Config MakeConfig() {
  mozc::config::Config config = mozc::config::ConfigHandler::DefaultConfig();
  config.set_use_kana_modifier_insensitive_conversion(false);
  config.set_use_typing_correction(false);
  // 英数字は半角を先に出す。
  for (mozc::config::Config::CharacterFormRule& rule :
       *config.mutable_character_form_rules()) {
    if (rule.group() == "A" || rule.group() == "0") {
      rule.set_conversion_character_form(mozc::config::Config::HALF_WIDTH);
    }
  }
  return config;
}

struct Item {
  int index;
  int32_t consumed;
  std::string value;
};

}  // namespace

struct MozcEngine {
  explicit MozcEngine(std::unique_ptr<mozc::Engine> engine)
      : engine(std::move(engine)),
        converter(this->engine->GetConverter()),
        composer(mozc::composer::Table::GetSharedDefaultTable(), request,
                 config) {}

  mozc::ConversionRequest NewRequest(int max_candidates) const {
    mozc::ConversionRequest::Options options;
    options.request_type = mozc::ConversionRequest::PREDICTION;
    options.max_conversion_candidates_size = max_candidates;
    options.use_actual_converter_for_realtime_conversion = true;
    options.create_partial_candidates = true;
    return mozc::ConversionRequestBuilder()
        .SetComposer(composer)
        .SetRequestView(request)
        .SetConfigView(config)
        .SetOptions(std::move(options))
        .Build();
  }

  const mozc::commands::Request request = MakeRequest();
  const mozc::config::Config config = MakeConfig();
  std::unique_ptr<mozc::Engine> engine;
  std::shared_ptr<const mozc::ConverterInterface> converter;
  mozc::composer::Composer composer;
  mozc::Segments segments;
  std::string reading;
  std::vector<Item> items;
};

MozcEngine* mozc_engine_create(const char* data_path,
                               const char* profile_directory) {
  mozc::SystemUtil::SetUserProfileDirectory(profile_directory);
  mozc::config::CharacterFormManager::GetCharacterFormManager()->ReloadConfig(
      MakeConfig());
  auto data = mozc::DataManager::CreateFromFile(data_path);
  if (!data.ok()) return nullptr;
  auto engine = mozc::Engine::CreateEngine(*std::move(data));
  if (!engine.ok()) return nullptr;
  // 学習データは別のスレッドで読まれる。
  (*engine)->Wait();
  return new MozcEngine(*std::move(engine));
}

void mozc_engine_destroy(MozcEngine* engine) { delete engine; }

int32_t mozc_engine_convert(MozcEngine* engine, const char* reading,
                            int32_t max_candidates) {
  engine->items.clear();
  engine->reading = reading;
  engine->converter->CancelConversion(&engine->segments);
  engine->composer.Reset();
  engine->composer.SetPreeditTextForTestOnly(engine->reading);
  if (engine->reading.empty() ||
      !engine->converter->StartPrediction(engine->NewRequest(max_candidates),
                                          &engine->segments) ||
      engine->segments.conversion_segments_size() != 1) {
    return 0;
  }
  const mozc::Segment& segment = engine->segments.conversion_segment(0);
  const int length = mozc::Util::CharsLen(engine->reading);
  for (int i = 0;
       i < segment.candidates_size() && engine->items.size() < max_candidates;
       ++i) {
    const mozc::converter::Candidate& candidate = segment.candidate(i);
    const bool is_partial =
        candidate.attributes &
        mozc::converter::Attribute::PARTIALLY_KEY_CONSUMED;
    const int consumed =
        is_partial ? static_cast<int>(candidate.consumed_key_size) : length;
    engine->items.push_back({i, consumed, candidate.value});
  }
  return engine->items.size();
}

const char* mozc_engine_candidate(const MozcEngine* engine, int32_t index) {
  return engine->items[index].value.c_str();
}

int32_t mozc_engine_candidate_consumed(const MozcEngine* engine,
                                       int32_t index) {
  return engine->items[index].consumed;
}

bool mozc_engine_commit(MozcEngine* engine, int32_t index) {
  if (index < 0 || index >= engine->items.size()) return false;
  const Item item = std::move(engine->items[index]);
  engine->items.clear();
  mozc::Segments* segments = &engine->segments;
  const int length = mozc::Util::CharsLen(engine->reading);
  if (item.consumed < length) {
    const std::string head(
        mozc::Util::Utf8SubString(engine->reading, 0, item.consumed));
    const std::string rest(
        mozc::Util::Utf8SubString(engine->reading, item.consumed));
    if (!engine->converter->CommitPartialSuggestionSegmentValue(
            segments, 0, item.index, head, rest)) {
      return false;
    }
    // 残りの読みは次のconvertで変換し直すので、確定した文節だけを学習する。
    segments->erase_segment(segments->segments_size() - 1);
    engine->composer.Reset();
    engine->composer.SetPreeditTextForTestOnly(head);
  } else if (!engine->converter->CommitSegmentValue(segments, 0, item.index)) {
    return false;
  }
  engine->converter->FinishConversion(engine->NewRequest(1), segments);
  return true;
}

void mozc_engine_reset(MozcEngine* engine) {
  engine->items.clear();
  engine->converter->ResetConversion(&engine->segments);
}

bool mozc_engine_sync(MozcEngine* engine) {
  return engine->engine->Sync() && engine->engine->Wait();
}
