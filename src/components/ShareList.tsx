"use client";
import { useState } from "react";
import type { Dataset, GiftList } from "@/lib/types";
import { inList } from "@/lib/validation";
import * as actions from "@/lib/client-actions";

export default function ShareList({
  currentList,
  data,
  refresh,
}: {
  currentList: GiftList;
  data: Dataset;
  refresh: () => void;
}) {
  const publicIdeas = new Set(
    data.ideas.filter((i) => i.visibility === "public").map((i) => i.id),
  );
  const people = data.recipients.filter(
    (r) =>
      !r.deleted_at &&
      data.proposals.some(
        (p) =>
          p.recipient_id === r.id &&
          !p.archived_at &&
          publicIdeas.has(p.idea_id) &&
          inList(p, currentList.id, data.proposals),
      ),
  );
  const [checked, setChecked] = useState(() => people.map((r) => r.id));
  const [status, setStatus] = useState("");
  const [fallback, setFallback] = useState("");
  const [busy, setBusy] = useState(false);
  const ids = people.filter((r) => checked.includes(r.id)).map((r) => r.id);
  const disabled = busy || !ids.length;

  async function getLink() {
    if (disabled) return;
    setBusy(true);
    setStatus("");
    setFallback("");
    const result = await actions.createListLink(currentList.id, ids);
    setBusy(false);
    if (!result.ok || !result.data) {
      setStatus(result.ok ? "Lien indisponible." : result.error);
      return;
    }
    return location.origin + "/l/" + result.data;
  }

  if (!people.length)
    return <p>Aucune idée publique à partager dans cette liste.</p>;
  return (
    <>
      <p>
        Les invités verront uniquement les idées publiques des personnes
        cochées.
      </p>
      <fieldset
        disabled={busy}
        style={{ maxHeight: "28vh", overflowY: "auto", border: 0, padding: 0 }}
      >
        <legend>Personnes à inclure</legend>
        {people.map((r) => (
          <label
            key={r.id}
            style={{
              display: "flex",
              alignItems: "center",
              gap: 12,
              minHeight: 44,
            }}
          >
            <input
              type="checkbox"
              checked={checked.includes(r.id)}
              onChange={(e) => {
                setChecked(
                  e.target.checked
                    ? [...checked, r.id]
                    : checked.filter((id) => id !== r.id),
                );
                setStatus("");
                setFallback("");
              }}
            />
            {r.name}
          </label>
        ))}
      </fieldset>
      {!ids.length && <p role="status">Cochez au moins une personne.</p>}
      <button
        disabled={disabled}
        onClick={async () => {
          const link = await getLink();
          if (!link) return;
          try {
            await navigator.clipboard.writeText(link);
            setStatus("Lien copié");
          } catch {
            setFallback(link);
          }
        }}
      >
        Copier le lien
      </button>
      {fallback && (
        <label>
          Lien à copier
          <input readOnly value={fallback} onFocus={(e) => e.target.select()} />
        </label>
      )}
      {status && <p role="status">{status}</p>}
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          const f = new FormData(e.currentTarget),
            name = String(f.get("name")),
            channel = String(f.get("channel")),
            destination = String(f.get("destination"));
          const link = await getLink();
          if (!link) return;
          const r = await actions.recordShare(currentList.id, name, channel);
          if (!r.ok) {
            setStatus(r.error);
            return;
          }
          const message = `Bonjour ${name}, je t’invite à voir la liste « ${currentList.name} » sur La Hotte Humbert ✨ ${link}`;
          const url =
            channel === "whatsapp"
              ? "https://wa.me/?text=" + encodeURIComponent(message)
              : channel === "gmail"
                ? "https://mail.google.com/mail/?view=cm&to=" +
                  encodeURIComponent(destination) +
                  "&su=" +
                  encodeURIComponent(currentList.name) +
                  "&body=" +
                  encodeURIComponent(message)
                : "sms:" +
                  encodeURIComponent(destination) +
                  "?body=" +
                  encodeURIComponent(message);
          window.location.assign(url);
          refresh();
        }}
      >
        <label>
          À qui ?<input name="name" required maxLength={100} />
        </label>
        <label>
          Mode de partage
          <select name="channel">
            <option value="whatsapp">WhatsApp</option>
            <option value="gmail">Gmail</option>
            <option value="sms">SMS</option>
          </select>
        </label>
        <label>
          Email ou téléphone, facultatif
          <input name="destination" />
        </label>
        <button disabled={disabled}>Envoyer le lien ↗</button>
      </form>
      <small>
        Le canal s’ouvre avec le texte préparé. Vous confirmez l’envoi dans ce
        canal.
      </small>
    </>
  );
}
