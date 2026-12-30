#ifndef SKKISH_MOZC_ENGINE_H_
#define SKKISH_MOZC_ENGINE_H_

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Mozcの変換エンジン。1つのスレッドからだけ使う。
typedef struct MozcEngine MozcEngine;

/// 作れなければNULLを返す。
/// - data_path: mozc.data
/// - profile_directory: 学習を保存する、書き込み可能な既存のディレクトリ。プロセスで1つに限る。
MozcEngine *mozc_engine_create(const char *data_path, const char *profile_directory);
void mozc_engine_destroy(MozcEngine *engine);

/// readingを変換し、候補の数を返す。候補は次にconvert・commit・resetを呼ぶまで有効。
int32_t mozc_engine_convert(MozcEngine *engine, const char *reading, int32_t max_candidates);
/// UTF-8の候補。
const char *mozc_engine_candidate(const MozcEngine *engine, int32_t index);
/// 候補が読みの先頭から何文字を使うか。
int32_t mozc_engine_candidate_consumed(const MozcEngine *engine, int32_t index);

/// 直前のconvertの候補を確定し、学習する。
bool mozc_engine_commit(MozcEngine *engine, int32_t index);
/// 直前に確定した文字列とのつながりを忘れる。
void mozc_engine_reset(MozcEngine *engine);
/// 学習をファイルに書き、終わるまで待つ。
bool mozc_engine_sync(MozcEngine *engine);

#ifdef __cplusplus
}
#endif

#endif
