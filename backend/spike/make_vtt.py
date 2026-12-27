"""台本（「話者: 発言」のテキスト）を、Teams 風の VTT に変換する。

使い方: python backend/spike/make_vtt.py
meetings/ にある台本（01-*.txt など）を読み、同じ名前の .vtt を書き出す。
"""

import re
from html import escape
from pathlib import Path

MEETINGS_DIR = Path(__file__).parent / "meetings"
CHARS_PER_MINUTE = 350  # 話す速さ
TURN_GAP_MS = 300  # 話者が替わるときの間
MAX_CUE_CHARS = 40  # 1 つの字幕に入れる文字数の目安


def split_speech(speech: str) -> list[str]:
    """長い発言を文の切れ目で分ける。短い文は目安の長さまでまとめる。"""
    chunks: list[str] = []
    for sentence in re.findall(r"[^。？]+[。？]*", speech):
        if chunks and len(chunks[-1]) + len(sentence) <= MAX_CUE_CHARS:
            chunks[-1] += sentence
        else:
            chunks.append(sentence)
    return [chunk.strip() for chunk in chunks]


def format_time(ms: int) -> str:
    """ミリ秒を VTT の時刻（hh:mm:ss.ttt）にする。"""
    seconds, ms = divmod(ms, 1000)
    minutes, seconds = divmod(seconds, 60)
    hours, minutes = divmod(minutes, 60)
    return f"{hours:02}:{minutes:02}:{seconds:02}.{ms:03}"


def to_vtt(script: str) -> str:
    blocks = ["WEBVTT"]
    now = 0
    for line in script.splitlines():
        speaker, speech = line.split(": ", 1)
        for chunk in split_speech(speech):
            end = now + len(chunk) * 60_000 // CHARS_PER_MINUTE
            # VTT では & や < をそのまま書けないので escape する
            blocks.append(
                f"{format_time(now)} --> {format_time(end)}\n"
                f"<v {speaker}>{escape(chunk, quote=False)}</v>"
            )
            now = end
        now += TURN_GAP_MS
    return "\n\n".join(blocks) + "\n"


if __name__ == "__main__":
    for path in sorted(MEETINGS_DIR.glob("[0-9]*.txt")):
        vtt = to_vtt(path.read_text(encoding="utf-8"))
        path.with_suffix(".vtt").write_text(vtt, encoding="utf-8", newline="\n")
        print(f"{path.stem}.vtt: 字幕 {vtt.count(' --> ')} 個")
