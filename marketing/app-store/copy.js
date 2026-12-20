// NextBubble App Store campaign: every word on the screenshots.
// To add French, German, Italian or Portuguese: copy the `es` block, translate
// `head`/`sub`, rewrite the chats for that market, and take the UI strings from
// the app's own .lproj files. Headlines wrap on their own; keep them to 2–3 lines.
window.NB_COPY = {
  en: {
    ui: {
      message: 'Message', use: 'Use', conversation: 'Conversation', think: 'Help me think it through',
      tell: 'Tell it what you want to say', dismiss: 'Dismiss', insertFor: 'Insert for %@', messagesIn: 'Messages in this reply (%d)',
      check: 'Check who said what', chatShot: 'Chat screenshot', nMessages: '%d messages · 9:41',
      tapHint: 'Tap the speaker to change or exclude a line. Tap text to edit.', me: 'Me', them: 'Them',
      replyTo: 'Reply to “%@”', suggest: 'Suggest reply', polish: 'Rewrite', translate: 'Translate',
      goals: ['Show interest', 'Keep it open', 'Make plans', 'Wrap it up'], primary: 'EN',
      home: 'Home',
      style: 'Joe’s Bubbleprint', meta: 'From 214 messages · English', signature: 'You turn every plan into a dare.',
      refine: 'Refine with a chat', learned: 'What it’s learned', mostYou: 'Most you first',
      conclusions: [
        ['You open with “ok wait” when you change plans', 'ok wait what if we just walk there??'],
        ['You tease before you agree', 'fine. but you’re buying the first round 😏'],
        ['You sign off with a plan, not a goodbye', 'thursday. 8. don’t be late']],
      learn: 'Learn from my activity', learnDetail: 'Your typing and your edits. Stays on this iPhone.',
      savedEdits: 'Saved edits and examples', forgetAll: 'Forget all of it'
    },
    slides: {
      1: { head: ['Your words.', 'Their language.'], sub: 'A keyboard for every chat app.',
        who: 'Lucía', msgs: [[0, 'cena en mi casa el sábado 🍷'], [1, 'who’s going?'], [0, 'marta, dani y yo jaja'], [0, '¿te vienes? 👀']],
        field: 'only if you’re buying the first round 😏', draft: 'solo si la primera ronda la pagas tú 😏' },
      2: { head: ['Know what', 'to say.'], sub: 'Even when you both speak English.',
        who: 'Jamie', msgs: [[0, 'so is saturday still on?'], [1, 'yeah should be!'], [1, 'sorry, crazy week'], [0, 'be honest'], [0, 'do you actually want to come saturday or are you just being nice 🙃']],
        count: 5, replies: [
          ['Honest', 'i do wanna come lol i’m just not sure i can make it yet'],
          ['All in', 'yes!! count me in, i’ll be there by 9'],
          ['Bow out', 'honestly i’m wiped. skip this one and i’ll buy you a drink next week?']] },
      3: { head: ['Get what', 'they mean.'], sub: 'Slang included.',
        who: 'Nerea', msgs: [[1, 'sorry about last night, i was a mess 🙈'], [0, 'tía %no te rayes 😘% el finde lo hablamos']],
        copied: 'no te rayes 😘', meaning: 'don’t stress 😘',
        idea: 'vale 🥹 gracias por aguantarme', ideaMeaning: 'ok 🥹 thanks for putting up with me' },
      4: { head: ['One screenshot.', 'The whole story.'], sub: 'Share it, check every line, then reply.',
        who: 'Sam', msgs: [[1, 'hike sunday then?'], [1, 'should i invite jake?'], [0, 'yeah 😅']],
        lines: [['me', 'hike sunday then?'], ['me', 'should i invite jake?'], ['them', 'yeah 😅']], last: 'yeah 😅' },
      5: { head: ['Overthinking', 'their text?'], sub: 'Get a second opinion first.',
        who: 'Alex', msgs: [[1, 'we should get that drink sometime 🍸'], [0, 'haha maybe! work is insane rn']],
        read: 'They didn’t say no. A “maybe” with a reason often means busy, not uninterested, but one message can’t tell you which.',
        next: 'Make one easy, specific offer, then leave it with them.',
        replies: [['Keep it light', 'no rush! shout when work calms down 🍸'], ['Make plans', 'fair! thursday after work? one drink, i’ll keep it short']] },
      6: { head: ['It picks up', 'how you text.'], sub: 'Meet your Bubbleprint.' },
      7: { head: ['Right where', 'you text.'], sub: 'Nothing sends until you do.',
        who: 'Piso 🏠', group: true, msgs: [[0, 'Carla', '¿quién se ha comido mi yogur? 😤'], [0, 'Dani', 'yo no he sido 👀']],
        field: 'culpable 🙋 mañana te compro dos' }
    }
  },
  es: {
    ui: {
      message: 'Mensaje', use: 'Usar', conversation: 'Conversación', think: 'Dame otra perspectiva',
      tell: 'Indica qué quieres decir', dismiss: 'Cerrar', insertFor: 'Insertar para %@', messagesIn: 'Mensajes usados en esta respuesta (%d)',
      check: 'Revisa quién dijo qué', chatShot: 'Captura del chat', nMessages: '%d mensajes · 9:41',
      tapHint: 'Toca el nombre para cambiarlo o excluir una línea. Toca el texto para editarlo.', me: 'Yo', them: 'Otra persona',
      replyTo: 'Responder a «%@»', suggest: 'Sugerir respuesta', polish: 'Mejorar', translate: 'Traducir',
      goals: ['Mostrar interés', 'Dejarlo abierto', 'Hacer planes', 'Cerrar el tema'], primary: 'ES',
      home: 'Inicio',
      style: 'Bubbleprint de Joe', meta: 'De 214 mensajes · Español', signature: 'Conviertes cualquier plan en un reto.',
      refine: 'Afinar con un chat', learned: 'Lo que ha aprendido', mostYou: 'Lo más tuyo primero',
      conclusions: [
        ['Empiezas con «oye espera» cuando cambias de plan', 'oye espera y si vamos andando??'],
        ['Vacilas antes de decir que sí', 'vale. pero la primera ronda la pagas tú 😏'],
        ['Te despides con un plan, no con un adiós', 'jueves. a las 8. no llegues tarde']],
      learn: 'Aprender de mi actividad', learnDetail: 'Lo que escribes y corriges se queda en este iPhone.',
      savedEdits: 'Cambios y ejemplos guardados', forgetAll: 'Olvidarlo todo'
    },
    slides: {
      1: { head: ['Tus palabras.', 'Su idioma.'], sub: 'Un teclado para todas tus apps de chat.',
        who: 'Jake', msgs: [[0, 'drinks at mine on saturday 🍷'], [1, 'who’s going?'], [0, 'sophie, tom and me lol'], [0, 'you coming? 👀']],
        field: 'solo si la primera ronda la pagas tú 😏', draft: 'only if you’re buying the first round 😏' },
      2: { head: ['Sabrás qué', 'contestar.'], sub: 'Aunque habléis el mismo idioma.',
        who: 'Marta', msgs: [[0, '¿al final sigue en pie lo del sábado?'], [1, 'sí, en principio sí'], [1, 'perdona, semana de locos'], [0, 'dime la verdad'], [0, '¿te apetece venir de verdad o lo dices por quedar bien? 🙃']],
        count: 5, replies: [
          ['Sinceridad', 'que sí que me apetece jaja, es que aún no sé si llego'],
          ['Me apunto', '¡que sí! cuenta conmigo, a las 9 estoy ahí'],
          ['Mejor otro día', 'la verdad es que no puedo más esta semana… ¿te invito a algo la próxima?']] },
      3: { head: ['Pilla lo que', 'te dicen.'], sub: 'Jerga incluida.',
        who: 'Emma', msgs: [[1, 'sorry about last night, i was a mess 🙈'], [0, 'aw %don’t sweat it 😘% we’ll talk this weekend']],
        copied: 'don’t sweat it 😘', meaning: 'no te agobies 😘',
        idea: 'ok 🥹 thanks for putting up with me', ideaMeaning: 'vale 🥹 gracias por aguantarme' },
      4: { head: ['Una captura.', 'Toda la historia.'], sub: 'Compártela, revisa cada línea y responde.',
        who: 'Sergio', msgs: [[1, '¿ruta el domingo?'], [1, '¿le digo a Jaime que venga?'], [0, 'vale 😅']],
        lines: [['me', '¿ruta el domingo?'], ['me', '¿le digo a Jaime que venga?'], ['them', 'vale 😅']], last: 'vale 😅' },
      5: { head: ['¿Le estás dando', 'vueltas?'], sub: 'Pide una segunda opinión.',
        who: 'Alex', msgs: [[1, 'we should get that drink sometime 🍸'], [0, 'haha maybe! work is insane rn']],
        cardMeaning: 'jaja ¡quizá! ahora mismo el curro es una locura',
        read: 'No ha dicho que no. Un «maybe» con excusa suele ser falta de tiempo, no de interés, pero con un solo mensaje no se puede saber.',
        next: 'Haz una propuesta concreta y fácil, y deja que responda.',
        replies: [['Sin prisa', 'no rush! shout when work calms down 🍸', '¡sin prisa! avísame cuando se calme el curro 🍸'], ['Hacer planes', 'fair! thursday after work? one drink, i’ll keep it short', '¡normal! ¿el jueves después del curro? una copa y ya']] },
      6: { head: ['Aprende cómo', 'escribes.'], sub: 'Descubre tu Bubbleprint.' },
      7: { head: ['Justo donde', 'escribes.'], sub: 'No se envía nada hasta que tú lo envías.',
        who: 'Flat 4B 🏠', group: true, msgs: [[0, 'Tom', 'who ate my yoghurt 😤'], [0, 'Priya', 'wasn’t me 👀']],
        field: 'guilty 🙋 i’ll buy you two tomorrow' }
    }
  }
};
