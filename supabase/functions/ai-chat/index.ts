import { converse, type Card, type Weather } from "./conversation.ts";
import { type ClipMatch, promptLabel, suggestedSlot, rankOutfits, validChoice } from "./outfits.ts";
import { corsHeaders, json } from "../_shared/http.ts";
import { checkText, moderate, SafetyError, safetyInstructions, safetyNotice, unsafeText } from "./safety.ts";
import { requireUser } from "../_shared/supabase.ts";

const chatModel = "gpt-6-luna";
const maxImageCharacters = 700_000;
const maxBodyBytes = maxImageCharacters + 8192;

function validPhoto(value: unknown): value is string {
  if (typeof value !== "string" || value.length > maxImageCharacters || !value.startsWith("/9j/")) return false;
  try {
    return atob(value).endsWith("\xff\xd9");
  } catch {
    return false;
  }
}

async function readRequest(req: Request): Promise<Record<string, unknown> | null> {
  const reader = req.body?.getReader();
  if (!reader) return null;
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let size = 0;
  let raw = "";
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > maxBodyBytes) {
        void reader.cancel().catch(() => {});
        return null;
      }
      raw += decoder.decode(value, { stream: true });
    }
    const body: unknown = JSON.parse(raw + decoder.decode());
    return body && typeof body === "object" && !Array.isArray(body)
      ? body as Record<string, unknown> : null;
  } catch {
    return null;
  } finally {
    reader.releaseLock();
  }
}

Deno.serve(async (req) => {
  if (Deno.env.get("AI_CHAT_ENABLED") !== "true") {
    return json({ error: "AI 채팅은 아직 사용할 수 없습니다." }, 404);
  }
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    return await handleChat(req);
  } catch (error) {
    if (error instanceof Error && error.message === "QUOTA") {
      return json({ error: "채팅 요청 한도에 도달했습니다. 잠시 후 다시 시도해 주세요." }, 429);
    }
    if (error instanceof SafetyError) {
      const en = req.headers.get("accept-language")?.toLowerCase().startsWith("en") ?? false;
      return json({ code: error.code, error: safetyNotice(error.code, en) }, error.code === "blocked" ? 422 : 503);
    }
    if (error instanceof Error && error.message === "로그인이 필요합니다.") {
      return json({ error: "Session expired" }, 401);
    }
    // Never log upstream bodies, request data, image URLs or LangGraph state.
    console.error("patri_chat_request_failed");
    return json({ error: "채팅 요청을 처리하지 못했습니다." }, 503);
  }
});

async function handleChat(req: Request) {
  const { user, userClient, adminClient } = await requireUser(req);
  async function matches(label: string): Promise<ClipMatch[]> {
    const { data, error } = await userClient.rpc("patri_clip_matches", { p_label: label });
    if (error) {
      console.warn("Closet vector search unavailable", error.code);
      return [];
    }
    return data ?? [];
  }

  const body = await readRequest(req);
  if (new URL(req.url).pathname.endsWith("/outfits")) {
    const { occasion, style } = body ?? {};
    if (typeof occasion !== "string" || typeof style !== "string" || !validChoice(occasion, style)) {
      return json({ error: "Invalid outfit choices" }, 400);
    }
    return json(await wardrobe(occasion, style, ""));
  }
  async function wardrobe(occasion: string, style: string, weather: Weather) {
    const rows = [];
    for (let offset = 0; ; offset += 100) {
      const { data, error } = await userClient.from("clothes")
        .select("id,main_category,display_name,subcategory,main_color,style_tags,season,image_path,background_removed_image_path")
        .eq("user_id", user.id).is("deleted_at", null).order("id").range(offset, offset + 99);
      if (error) throw error;
      rows.push(...data);
      if (data.length < 100) break;
    }
    const visual = await matches(occasion + "." + style);
    return rankOutfits(rows, occasion, style, visual, weather);
  }
  if (!body || typeof body.room_id !== "number" || !Number.isSafeInteger(body.room_id)
    || body.room_id <= 0 || typeof body.content !== "string" || !body.content.trim()) {
    return json({ error: "채팅 요청의 내용이나 크기가 올바르지 않습니다." }, 400);
  }
  const photo = body.image;
  if (photo !== undefined && !validPhoto(photo)) return json({ error: "Invalid JPEG" }, 400);
  const content = body.content.trim();
  if (content.length > 1000) return json({ error: "메시지는 1000자 이하로 입력해주세요." }, 400);

  const { data: room, error: roomError } = await userClient
    .from("chat_rooms").select("id,title").eq("id", body.room_id).eq("user_id", user.id).single();
  if (roomError || !room) return json({ error: "채팅방을 찾을 수 없습니다." }, 404);

  const roomID = body.room_id;
  const { data: last, error: stateError } = await userClient.from("chat_messages")
    .select("id,patri").eq("chat_room_id", roomID).order("id", { ascending: false }).limit(1).maybeSingle();
  if (stateError) throw stateError;
  const previousID = last?.id ?? 0;
  const stale = () => json({ error: "다른 대화가 추가됐어요. 채팅방을 다시 열어주세요." }, 409);
  if (body.previous_id !== undefined && body.previous_id !== previousID) return stale();

  checkText(content);
  const recommendedIDs: string[] = [];
  async function savedStyle() {
    const { data, error } = await userClient.from("chat_messages")
      .select("patri").eq("patri->>saved", "true").order("id", { ascending: false }).limit(1).maybeSingle();
    if (error) throw error;
    return data?.patri?.style;
  }
  async function shape() {
    const { data, error } = await userClient.from("body_measurements").select("body_shape_code")
      .eq("user_id", user.id).order("measured_at", { ascending: false }).limit(1).maybeSingle();
    if (error) throw error;
    return data?.body_shape_code;
  }
  async function chat(): Promise<string> {
    const apiKey = Deno.env.get("OPENAI_API_KEY");
    if (!apiKey) throw new Error("No model key");
    const { data: reserved, error: quotaError } = await adminClient.rpc("reserve_ai_chat_request", {
      p_user: user.id,
    });
    if (quotaError) throw quotaError;
    if (reserved !== true) throw new Error("QUOTA");

    await moderate(apiKey, content, typeof photo === "string" ? photo : undefined);
    const { data: messages, error: messagesError } = await userClient
      .from("chat_messages").select("id,sender_type,content,model_name").eq("chat_room_id", roomID).lte("id", previousID)
      .in("sender_type", ["user", "assistant"]).order("id", { ascending: false }).limit(12);
    if (messagesError) throw messagesError;

    // Exclude both halves of guided turns, including locally generated fit tips.
    const input = (messages ?? []).filter((message, index, all) =>
      message.sender_type === "assistant" ? message.model_name !== "langgraph" :
      index > 0 && all[index - 1].model_name !== "langgraph"
    ).slice(0, 8).reverse().map((message) => {
      const assistant = message.sender_type === "assistant";
      const text = typeof message.content === "string" ? message.content : "";
      const previous = assistant ? text.split(/\n\n(?:내 옷장 후보|From your closet) · /)[0] : text;
      return { role: assistant ? "assistant" : "user", content: previous.slice(0, 600) };
    });
    const safeHistory = input.filter(turn => !unsafeText(turn.content));
    const current = photo ? [
      { type: "text", text: content },
      { type: "image_url", image_url: { url: "data:image/jpeg;base64," + photo, detail: "low" } },
    ] : content;
    const openAIResponse = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      signal: AbortSignal.timeout(15000),
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        model: chatModel,
        store: false,
        reasoning_effort: "none",
        max_completion_tokens: 300,
        messages: [{ role: "system", content: "You are 패트리, a friendly personal stylist. Reply concisely in the language of the user. Use the conversation for follow-up questions. When given a photo, briefly identify the garment and color before giving advice. Earlier photos are unavailable. Give styling advice without assuming ownership. Closet matches are displayed separately. Ask about the occasion, clothes or weather when needed. " + safetyInstructions }, ...safeHistory, { role: "user", content: current }],
      }),
    });
    if (!openAIResponse.ok) throw new Error(`OpenAI request failed: ${openAIResponse.status}`);
    const openAI = await openAIResponse.json();
    let answer = openAI.choices?.[0]?.message?.content?.trim();
    if (openAI.choices?.[0]?.message?.refusal || openAI.choices?.[0]?.finish_reason === "content_filter") {
      throw new SafetyError("blocked");
    }
    if (typeof answer !== "string" || !answer) throw new Error("OpenAI response was empty.");
    if (answer.includes(safetyInstructions.slice(0, 40)) || answer.includes("You are 패트리, a friendly personal stylist")) {
      throw new SafetyError("blocked");
    }
    await moderate(apiKey, answer);

    if (photo || /내 옷장|내 옷으로|보유한 옷|my (closet|wardrobe)/i.test(content)) {
      // Match the suggested style locally. Keep private names out of OpenAI requests.
      const visual = await matches(promptLabel(content + " " + answer));
      const categories = new Set<string>();
      const ids = visual.filter(item => {
        if (categories.has(item.category)) return false;
        categories.add(item.category);
        return true;
      }).map(item => item.clothing_id);
      if (ids.length) {
        const { data } = await userClient.from("clothes").select("id,main_category,display_name,subcategory")
          .eq("user_id", user.id).is("deleted_at", null).in("id", ids);
        const names = (data ?? []).filter(row => suggestedSlot(row.main_category, answer))
          .map(row => ({ id: row.id, name: (row.display_name || row.subcategory || "").replace(/[\r\n]/g, " ").slice(0, 40) }))
          .filter(row => row.name && !unsafeText(row.name)).slice(0, 3)
          .map(row => { recommendedIDs.push(row.id); return row.name; });
        if (names.length) answer += "\n\n" + (/[가-힣]/.test(answer) ? "내 옷장 후보 · " : "From your closet · ") + names.join(" · ");
      }
    }

    return answer;
  }

  // Legacy builds have no card renderer. Preserve their text and photo experience.
  const { answer, card } = body.guided === true
    ? await converse({ content, photo: !!photo, previous: last?.patri as Card | undefined, wardrobe, savedStyle, shape, chat })
    : { answer: await chat(), card: null };
  checkText(answer);
  // Card metadata is already account-scoped. Feedback joins by message ID, never copies photos.
  const metadata = card && recommendedIDs.length ? { ...card, recommended_ids: recommendedIDs } : card;
  const model = !card || card.stage === "chat" ? chatModel : "langgraph";
  const { data: id, error: insertError } = await adminClient.rpc("save_patri_turn", {
    p_owner: user.id, p_room: roomID, p_previous: previousID, p_question: photo ? "📷 " + content : content,
    p_answer: answer, p_model: model, p_patri: metadata,
  });
  if (insertError) throw insertError;
  if (id == null) return stale();
  if (model === chatModel) await adminClient.from("ai_request_logs").insert({
    user_id: user.id, chat_room_id: roomID, request_type: "chat", model_name: chatModel,
    request_payload: { room_id: roomID }, response_payload: { success: true }, success: true,
  });
  return json({ id, user_message: content, ai_message: answer, patri: card, error: false });
}
