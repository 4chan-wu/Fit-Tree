import { type Card, converse } from "./conversation.ts";
import { rankOutfits } from "./outfits.ts";

function check(ok: unknown, message: string) {
  if (!ok) throw new Error(message);
}

function session(categories = ["top", "top", "bottom", "shoes", "outer"]) {
  let previous: Card | undefined;
  const calls = { shape: 0, chat: 0, closet: 0 };
  async function send(content: string, photo = false) {
    const { card } = await converse({
      content,
      photo,
      previous,
      wardrobe: (occasion, style, weather) => {
        calls.closet++;
        return Promise.resolve(rankOutfits(
          categories.map((main_category, id) => ({
            main_category,
            id,
            season: ["winter", "spring", "summer", "fall"],
          })),
          occasion,
          style,
          [],
          weather,
        ));
      },
      savedStyle: () => Promise.resolve("bold"),
      shape: () => {
        calls.shape++;
        return Promise.resolve("rectangle");
      },
      chat: () => {
        calls.chat++;
        return Promise.resolve("model reply");
      },
    });
    previous = JSON.parse(JSON.stringify(card));
    return card;
  }
  return { send, calls };
}

Deno.test("three choices to an outfit, swap locks all other IDs, explicit save and fit only", async () => {
  const { send, calls } = session();
  check((await send("내 옷장으로 코디")).stage === "occasion", "occasion");
  const style = await send("출근");
  check(style.choices[0] === "포인트 있게" && style.occasion === "work", "preference");
  const first = await send("깔끔하게");
  check(first.items.length === 4 && first.style === "clean", "look");
  const next = await send("상의만 바꿔줘");
  check(next.items.every((item, index) => (item.id !== first.items[index].id) === (index === 0)), "locked IDs");
  check((await send("오늘의 코디로 저장")).saved && !calls.shape, "save");
  await send("내 체형으로 핏 조언");
  check(calls.shape === 1 && calls.chat === 0, "no paid calls");
  check((await send("조건 다시 고르기")).occasion === "auto", "reset");
});

Deno.test("empty, dress and deleted garment cases", async () => {
  check((await session(["top"]).send("깔끔한 출근 코디")).stage === "empty", "missing bottom");
  const rows = ["dress"];
  const { send } = session(rows);
  check((await send("편안한 데이트 코디")).items[0].main_category === "dress", "dress");
  check((await send("원피스만 바꿔줘")).items[0].id === 0, "no alternative");
  rows.pop();
  check(!(await send("오늘의 코디로 저장")).saved, "removed");
});

Deno.test("English, local weather, free chat and photo override", async () => {
  const { send, calls } = session();
  check((await send("Style my closet")).choices.includes("Work"), "English");
  await send("Work");
  const look = await send("Relaxed");
  check(look.occasion === "work" && look.style === "relaxed", "choices");
  check((await send("Make it warmer")).weather === "cold", "weather");
  await send("What color should I wear to work?");
  await send("내 옷장으로 코디", true);
  check(calls.chat === 2 && calls.closet === 2, "free text and photo");
  await send("비 오는 날 코디");
  await send("학교");
  check((await send("편안하게")).weather === "rain", "weather persisted");
});

Deno.test("chat interruptions preserve the selected outfit without storing nested history", async () => {
  const { send, calls } = session();
  const selected = await send("깔끔한 출근 코디");
  await send("옷을 어떻게 관리할까?");
  const question = await send("니트 세탁은?");
  check(question.choices.includes("이전 코디 보기") && !question.resume?.resume, "resume button");
  const result = await send("이전 코디 보기");
  check(result.items.length && result.items.every((item, i) => item.id === selected.items[i].id), "resume ids");
  check(calls.chat === 2, "only questions use the model");
});

Deno.test("quiz answers, next question and closet transition are local", async () => {
  const { send, calls } = session();
  const first = await send("패션 상식 퀴즈");
  const feedback = await send(first.choices[0]);
  const next = await send(feedback.choices[0]);
  check(next.quizIndex === 1 && next.choices[1] === "롤업", "next quiz");
  const done = await send("롤업");
  check((await send(done.choices[0])).stage === "occasion" && calls.chat === 0, "return to closet");
});
