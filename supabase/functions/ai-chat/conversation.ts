import { Annotation, END, START, StateGraph } from "npm:@langchain/langgraph@1.8.1";
import { promptLabel, type rankOutfits, suggestedSlot } from "./outfits.ts";

type Items = ReturnType<typeof rankOutfits>;
export type Weather = "cold" | "hot" | "rain" | "";
export type Card = {
  stage: "occasion" | "style" | "look" | "empty" | "chat" | "quiz";
  occasion: string;
  style: string;
  weather: Weather;
  items: Items;
  choices: string[];
  saved?: boolean;
  quizIndex?: number;
  // At most one level. Preserve a look while answering a free-form question.
  resume?: Card;
};
type Request = {
  content: string;
  photo: boolean;
  previous?: Card;
  wardrobe: (occasion: string, style: string, weather: Weather) => Promise<Items>;
  savedStyle: () => Promise<string | undefined>;
  shape: () => Promise<string | undefined>;
  chat: () => Promise<string>;
};

const labels = {
  work: ["출근", "Work"],
  school: ["학교", "School"],
  date: ["데이트", "Date night"],
  walk: ["가벼운 외출", "Walk"],
  clean: ["깔끔하게", "Polished"],
  relaxed: ["편안하게", "Relaxed"],
  bold: ["포인트 있게", "Bold"],
  auto: ["패트리에게 맡기기", "Surprise me"],
  start: ["내 옷장으로 코디", "Style my closet"],
  top: ["상의만 바꿔줘", "Swap top"],
  bottom: ["하의만 바꿔줘", "Swap bottom"],
  dress: ["원피스만 바꿔줘", "Swap dress"],
  outer: ["아우터만 바꿔줘", "Swap jacket"],
  shoes: ["신발만 바꿔줘", "Swap shoes"],
  save: ["오늘의 코디로 저장", "Save today's look"],
  warmer: ["더 따뜻하게", "Make it warmer"],
  shape: ["내 체형으로 핏 조언", "Use my shape for fit tips"],
  resume: ["이전 코디 보기", "Show previous look"],
  quiz: ["패션 상식 퀴즈", "Try a fashion quiz"],
  more: ["다음 문제", "Next question"],
  again: ["다른 조합", "Another look"],
  restart: ["조건 다시 고르기", "Start over"],
} as const;
type Label = keyof typeof labels;
const occasions: Label[] = ["work", "school", "date", "walk"];
const styles: Label[] = ["clean", "relaxed", "bold"];
const slots: Label[] = ["top", "bottom", "dress", "shoes", "outer"];

function plan({ content, photo, previous }: Request) {
  const key = (Object.keys(labels) as Label[]).find((k) =>
    labels[k].some((label) => label.toLowerCase() === content.toLowerCase())
  );
  const look = previous?.stage === "look";
  const fresh = key === "start" || key === "restart" ||
    /내일 일정 맞춤 코디|plan an outfit for tomorrow/i.test(content);
  const keep = !fresh && previous && previous.stage !== "chat" && previous.stage !== "quiz";
  let [occasion, style] = promptLabel(content).split(".");
  if (key && occasions.includes(key)) occasion = key;
  if (key && styles.includes(key)) style = key;
  const weather: Weather = /쌀쌀|추운|따뜻하게|cold|chilly|warmer/i.test(content)
    ? "cold"
    : /더운|시원하게|hot day/i.test(content)
    ? "hot"
    : /비 오는|비오는|rainy/i.test(content)
    ? "rain"
    : keep
    ? previous.weather
    : "";
  const base = {
    occasion: keep && occasion === "auto" ? previous.occasion : occasion,
    style: keep && style === "auto" ? previous.style : style,
    weather,
  };
  const route = (node: "chat" | "quiz" | "askOccasion" | "askStyle" | "retrieve" | "fit", action?: Label) => ({
    ...base,
    node,
    action,
    en: !/[가-힣]/.test(content),
  });

  if (photo) return route("chat");
  if (
    key === "quiz" || previous?.stage === "quiz" && previous.quizIndex !== undefined &&
      (key === "more" || !key && previous.choices.includes(content))
  ) return route("quiz", key);
  if (look && key === "resume") return route("retrieve", key);
  if (look && key === "shape") return route("fit", key);
  if (look && (key === "save" || /^(저장|저장해줘|save)$/i.test(content))) return route("retrieve", "save");
  if (look && (key === "warmer" || key === "again" || /다른 조합|다른 코디|별로야/.test(content))) {
    return route("retrieve", key ?? "again");
  }
  if (look && /바꿔|교체|swap|change/i.test(content)) {
    const slot = slots.find((s) => suggestedSlot(s, content));
    if (slot) return route("retrieve", slot);
  }
  if (key === "auto") return route("retrieve", "auto");
  const choosing = previous?.stage === "occasion" || previous?.stage === "style" || look;
  const outfit = fresh || !!key && occasions.includes(key) ||
    /코디(해|를? ?추천|[!?. ]*$)|뭐 ?입|옷 ?골라|룩 ?추천|what (?:should|can) i wear|style my closet|(?:suggest|plan|pick) (?:an? )?outfit|outfit for/i
      .test(content);
  if (
    !outfit && !(choosing && (occasion !== "auto" || style !== "auto") && content.length <= 18 &&
      !/[?？]|어떻게|어때|왜|what|how/i.test(content))
  ) return route("chat");
  if (base.occasion === "auto" && (!keep || previous.stage === "occasion")) return route("askOccasion");
  if (base.style === "auto") return route("askStyle");
  return route("retrieve");
}

const State = Annotation.Root({
  request: Annotation<Request>(),
  plan: Annotation<ReturnType<typeof plan>>(),
  candidates: Annotation<Items>(),
  answer: Annotation<string>(),
  card: Annotation<Card>(),
});
type State = typeof State.State;

function reply(
  { plan: p }: State,
  stage: Card["stage"],
  text: string,
  actions: Label[],
  items: Items = [],
  saved = false,
) {
  const { occasion, style, weather, en } = p;
  const choices: string[] = actions.map((key) => labels[key][en ? 1 : 0]);
  return { answer: text, card: { stage, occasion, style, weather, choices, items, saved } };
}

async function askStyle(s: State) {
  const preferred = await s.request.savedStyle();
  const ordered = styles.slice();
  const remembered = ordered.find((key) => key === preferred);
  if (remembered) ordered.unshift(...ordered.splice(ordered.indexOf(remembered), 1));
  const intro = remembered
    ? (s.plan.en ? "Your last saved style is first. " : "지난번 저장한 스타일을 맨 앞에 뒀어요. ")
    : "";
  return reply(s, "style", intro + (s.plan.en ? "What mood do you want?" : "어떤 느낌으로 입고 싶어요?"), [
    ...ordered,
    "auto",
  ]);
}

function present(s: State) {
  const { en, action, weather } = s.plan;
  const t = (ko: string, english: string) => en ? english : ko;
  const old = s.request.previous?.items ?? [];
  const group = (slot: string) => s.candidates.filter((item) => item.main_category === slot);
  const current = old.flatMap((item) => group(item.main_category).filter((row) => row.id === item.id));
  const base = group("top").length && group("bottom").length ? ["top", "bottom"] : ["dress"];
  if (
    action === "again" && group("dress").length && base.length === 2 &&
    !old.some((i) => i.main_category === "dress")
  ) {
    base.splice(0, 2, "dress");
  }
  const targeted = action &&
    (slots.includes(action) || action === "save" || action === "warmer" || action === "resume");
  if (targeted && old.length !== current.length) {
    return reply(
      s,
      "empty",
      t("옷장이 바뀌었어요. 지금 있는 옷으로 다시 골라볼까요?", "Your closet changed. Pick a fresh look?"),
      ["auto", "restart"],
    );
  }
  if (!group(base[0]).length && !targeted) {
    return reply(
      s,
      "empty",
      t(
        "옷장에 상의와 하의 한 벌 또는 원피스를 등록한 뒤 다시 눌러주세요.",
        "Add a top and bottom or a dress to your closet, then try again.",
      ),
      ["auto", "restart"],
    );
  }
  const next = (slot: string) => {
    const rows = group(slot);
    const index = rows.findIndex((row) => old.some((i) => i.id === row.id));
    return rows[(index + 1) % rows.length];
  };
  let items = targeted ? current : [...base, "shoes", "outer"].flatMap((slot) => {
    const rows = group(slot);
    return rows.length ? [action === "again" ? next(slot) : rows[0]] : [];
  });
  let text = t(
    "옷장에서 이 조합을 골랐어요. 바꾸고 싶은 옷이 있나요?",
    "Here’s a look from your closet. Want to swap a piece?",
  );
  if (weather === "rain") {
    text = t(
      "비 오는 날엔 바지 밑단이 젖지 않게 살짝 접어 보세요. 신발은 방수 여부를 확인해 주세요.",
      "Keep hems clear of puddles and check your shoes for water resistance.",
    );
  }
  if (weather === "hot") {
    text = t(
      "더운 날엔 가벼운 소재로 입고 겉옷은 실내에서만 걸쳐 보세요.",
      "Choose breathable layers and keep a jacket for indoors.",
    );
  }
  if (weather === "cold") {
    text = t("쌀쌀한 날엔 얇은 이너를 한 겹 더 입어 보세요.", "Add a light base layer for chilly weather.");
  }
  if (action === "save") {
    text = s.plan.style === "auto" ? t("오늘의 코디로 저장했어요.", "Saved for today.") : t(
      "오늘의 코디로 저장했어요. 다음엔 이 스타일을 먼저 보여드릴게요.",
      "Saved for today. I’ll show this style first next time.",
    );
  }
  if (action === "warmer") {
    const coat = group("outer")[0];
    if (coat) items = [...current.filter((item) => item.main_category !== "outer"), coat];
    else {text = t(
        "옷장에 맞는 겉옷이 없어요. 가지고 있는 이너를 겹쳐 입어 보세요.",
        "No matching jacket yet. Try layering a base tee underneath.",
      );}
  }
  if (action && slots.includes(action)) {
    if (current.some((item) => item.main_category === action) && group(action).length > 1) {
      items = current.map((item) => item.main_category === action ? next(action) : item);
      text = t("다른 옷은 그대로 두고 한 벌만 바꿨어요.", "I swapped just that piece and kept the rest.");
    } else {text = t(
        "그 부위는 교체할 다른 옷이 없어서 그대로 뒀어요.",
        "There’s no alternative for that piece yet.",
      );}
  }
  const changes = slots.filter((slot) =>
    group(slot).length > 1 && items.some((item) => item.main_category === slot)
  );
  const actions: Label[] = action === "save" ? [] : ["save"];
  actions.push(...changes);
  if (changes.length || group("dress").length && group("top").length && group("bottom").length) {
    actions.push("again");
  }
  if (weather !== "cold") actions.push("warmer");
  actions.push("shape", "restart");
  return reply(s, "look", text, actions, items, action === "save");
}

async function fit(s: State) {
  const shape = await s.request.shape();
  const tips: Record<string, string[]> = {
    triangle: [
      "상의에 밝은 색이나 작은 디테일을 더해 시선을 위로 모아 보세요.",
      "Try a bright detail near the neckline to draw the eye up.",
    ],
    inverted_triangle: [
      "하의에 여유 있는 실루엣을 더하면 어깨와 균형을 맞추기 좋아요.",
      "Try a fuller hem to balance your shoulders.",
    ],
    rectangle: [
      "허리선을 살짝 잡거나 상의 앞부분만 넣어 입어 보세요.",
      "Define the waist with a belt or a small front tuck.",
    ],
  };
  const tip = tips[shape ?? ""] ??
    [
      "저장된 체형 정보가 없어요. 체형 측정 후 다시 시도해 주세요.",
      "Save a body measurement first to get fit tips.",
    ];
  const previous = s.request.previous!;
  return {
    answer: tip[s.plan.en ? 1 : 0],
    card: {
      ...previous,
      saved: false,
      choices: previous.choices.filter((choice) => !labels.shape.some((label) => label === choice)),
    },
  };
}

const quizzes = [
  {
    question: [
      "같은 색의 밝기와 진하기를 달리해 입는 방법은?",
      "What do you call combining different shades of one color?",
    ],
    options: [["톤 온 톤", "배색 대비"], ["Tone on tone", "Contrasting colors"]],
    correct: 0,
    tip: [
      "연한 하늘색 셔츠에 짙은 남색 바지를 입으면 톤 온 톤 코디가 돼요.",
      "Try a light blue shirt with navy trousers for a tone-on-tone look.",
    ],
  },
  {
    question: ["청바지 밑단을 밖으로 접어 올리는 스타일링은?", "What do you call rolling up the hems of jeans?"],
    options: [["레이어링", "롤업"], ["Layering", "Cuffing"]],
    correct: 1,
    tip: [
      "롤업은 밑단을 접어 기장을 조절하는 방법이에요. 신발을 보여주고 싶을 때 활용해 보세요.",
      "Cuffing shortens the hem and puts your shoes on display.",
    ],
  },
];

function quiz(s: State) {
  const { previous, content } = s.request;
  const lang = s.plan.en ? 1 : 0;
  const index = s.plan.action === "quiz" ? 0 : previous?.quizIndex ?? 0;
  const q = quizzes[index];
  const result = reply(s, "quiz", q.question[lang], ["start"]);
  if (s.plan.action === "quiz" || s.plan.action === "more") {
    result.card.choices.unshift(...q.options[lang]);
    return { ...result, card: { ...result.card, quizIndex: index } };
  }
  const correct = content === q.options[lang][q.correct];
  const intro = correct ? ["정답이에요! ", "Correct! "] : ["아쉬워요. ", "Almost! "];
  result.answer = intro[lang] + q.tip[lang];
  const next = index + 1;
  if (next < quizzes.length) result.card.choices.unshift(labels.more[lang]);
  return { ...result, card: { ...result.card, quizIndex: next < quizzes.length ? next : undefined } };
}

async function chat(s: State) {
  const previous = s.request.previous;
  const resume = previous?.stage === "look" ? previous : undefined;
  const result = reply(s, "chat", await s.request.chat(), resume ? ["resume", "start"] : ["start"]);
  return { ...result, card: { ...result.card, resume } };
}

// A fresh invocation restores only server-owned state. No user data lives in process memory between turns.
const graph = new StateGraph(State)
  .addNode("intent", (s) => ({ plan: plan(s.request) }))
  .addNode(
    "askOccasion",
    (s) =>
      reply(s, "occasion", s.plan.en ? "Where are you headed?" : "어디에 입고 갈 옷을 찾으세요?", [
        ...occasions,
        "auto",
      ]),
  )
  .addNode("askStyle", askStyle)
  .addNode(
    "retrieve",
    async (s) => ({ candidates: await s.request.wardrobe(s.plan.occasion, s.plan.style, s.plan.weather) }),
  )
  .addNode("present", present)
  .addNode("fit", fit)
  .addNode("chat", chat)
  .addNode("quiz", quiz)
  .addEdge(START, "intent")
  .addConditionalEdges("intent", (s) => s.plan.node, [
    "askOccasion",
    "askStyle",
    "retrieve",
    "fit",
    "chat",
    "quiz",
  ])
  .addEdge("retrieve", "present")
  .addEdge("askOccasion", END).addEdge("askStyle", END).addEdge("present", END)
  .addEdge("quiz", END).addEdge("fit", END).addEdge("chat", END).compile();

export async function converse(request: Request) {
  if (request.previous?.resume) request = { ...request, previous: request.previous.resume };
  const { answer, card } = await graph.invoke({ request });
  return { answer, card };
}
