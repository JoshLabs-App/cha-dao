#!/usr/bin/env python3
"""生成 App 内置的样例内容：一本《使用指南》+ 一课。

为什么要有它（2026-09-23）：内容全部移出安装包之后，空装的 App 会是一片空白 ——
苹果审核对「没有内容」会拒，用户第一次打开也无从下手。
所以内置一份**讲 App 自己怎么用**的样例：零版权风险，又刚好把每个功能演示一遍。

输出：ios/ChaDao/Resources/sample/ 与 android/app/src/main/assets/sample/
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

BOOK_ID = "GUIDE"
BOOK_NAME = "使用指南"

CHAPTERS = [
    [
        "「查到」是一个研读工具：把长文按段落排开，逐段做标注和笔记，按课编排问题与参考答案，再给小组排出进度。",
        "它本身不带内容。你在「我的 → 内容库」里下载内容包，装好之后离线可用；不想要了随时删掉。内容包也可以来自别人整理的地址。",
        "这一本《使用指南》就是一个样例：你现在读的每一段，都能试一遍下面讲到的功能。",
        "往下读之前，先试一件事：**双击这一段**，它会被涂上颜色。再双击一次就取消。",
    ],
    [
        "阅读时正文是按段落连排的，不是一行一句 —— 一段话的语气和逻辑要连着读才对。",
        "**双击**任意一段可以画重点，四支笔的颜色在底部小条里换。**长按**会弹出小条：收藏、换色、写笔记都在那儿。",
        "右上角那支笔点亮之后，**单击就是画** —— 不用双击，适合连着标好几段。",
        "同样在右上角：翻页的箭头、目录、朗读、以及更多设置（字号、深浅色、中英对照）。",
        "朗读可以用录音或系统语音，念到哪一段就高亮哪一段，页面跟着滚。听过的段落会留在本机，没网也能重听。",
    ],
    [
        "如果你要带一个小组，去「日程」建一份排期：读哪一部分、每次多少、星期几、几点到几点 —— 整轮日期会自动排开。",
        "名单分三段：轮值、固定成员、临时成员。轮值按名单顺序自动排，某一次要换人就在那一次上改，不影响后面的轮次。",
        "每次聚会可以派任务、贴会议链接、一键把安排分享到群里。聚会前三天、两天、一天各提醒一次，当天再提前提醒一次。",
        "每一课读完，页面最下面固定有两问。那两问不是考试题，是让这一次读的东西落到自己身上 —— 写下来的会存进「领受」。",
    ],
]

LESSON = {
    "id": "guide-01",
    "title": "先读一遍，再动手",
    "passage": {"book": BOOK_NAME, "start": {"chapter": 1, "verse": 1}, "end": {"chapter": 1, "verse": 4}},
    "genre": "说明",
    "bigIdea": "工具要先用一遍才知道顺不顺手；这一课就是让你把每个动作都试一次。",
    "objectives": {
        "head": "知道内容是从哪里来的、怎么装",
        "heart": "愿意先读完一段再动手标注",
        "hands": "完成一次标注、一条笔记、一次朗读",
    },
    "flow": [
        {
            "kind": "观察",
            "leaderNote": "观察题只问「写了什么」，不问「这说明什么」。",
            "questions": [
                {"text": "第 1 段说这个工具做哪几件事？把动词圈出来。", "textualBasis": "使用指南 1:1",
                 "expectedAnswer": "排开、标注、编排、排出进度 —— 四个动作分别对应阅读、笔记、成课、排期。"},
                {"text": "内容是从哪里来的？", "textualBasis": "使用指南 1:2",
                 "expectedAnswer": "从「我的 → 内容库」下载内容包，也可以填别人给的地址。"},
            ],
        },
        {
            "kind": "解释",
            "leaderNote": "解释题要能在原文里指得出来。",
            "questions": [
                {"text": "为什么这一本指南本身要做成可以读的内容，而不是一段帮助文字？",
                 "textualBasis": "使用指南 1:3",
                 "expectedAnswer": "因为读它的过程本身就在演示功能：每一段都可以标注、朗读、写笔记。"},
            ],
        },
        {
            "kind": "应用",
            "leaderNote": "应用不要给清单，只留一个能马上做的动作。",
            "questions": [
                {"text": "现在挑一段你最想记住的，画上重点，并写一句为什么。",
                 "expectedAnswer": "（开放）"},
            ],
        },
    ],
    "structure": [
        {"label": "这是什么", "verses": "1:1-2"},
        {"label": "先试一下", "verses": "1:3-4"},
    ],
}


def main() -> int:
    books = {"books": [{"id": BOOK_ID, "name": BOOK_NAME, "chapters": len(CHAPTERS),
                        "group": "工具", "testament": "说明"}]}
    for base in [os.path.join(ROOT, 'ios/ChaDao/Resources/sample'),
                 os.path.join(ROOT, 'android/app/src/main/assets/sample')]:
        os.makedirs(os.path.join(base, 'cuv'), exist_ok=True)
        os.makedirs(os.path.join(base, 'lessons'), exist_ok=True)
        with open(os.path.join(base, 'cuv/_books.json'), 'w', encoding='utf-8') as f:
            json.dump(books, f, ensure_ascii=False)
        with open(os.path.join(base, f'cuv/{BOOK_ID}.json'), 'w', encoding='utf-8') as f:
            json.dump({'chapters': CHAPTERS}, f, ensure_ascii=False)
        with open(os.path.join(base, 'lessons/guide-01.json'), 'w', encoding='utf-8') as f:
            json.dump(LESSON, f, ensure_ascii=False)
        print('写好', base)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
