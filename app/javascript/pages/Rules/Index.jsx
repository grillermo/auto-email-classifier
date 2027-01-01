import { Head, router } from "@inertiajs/react";
import { useLayoutEffect, useRef, useState } from "react";

const CARD_ACTION_CLASS =
  "inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-xl hover:bg-surface-container transition-colors disabled:opacity-30 disabled:cursor-not-allowed";

function withPriorities(rules) {
  return rules.map((rule, index) => ({ ...rule, priority: index + 1 }));
}

function DeleteRuleButton({
  deleteUrl,
  ruleName,
  className = "inline-flex p-2 hover:bg-error-container rounded-lg text-on-surface-variant hover:text-error transition-all",
}) {
  const handleClick = () => {
    if (!confirm(`Delete "${ruleName}"? This cannot be undone.`)) return;

    router.delete(deleteUrl, { preserveScroll: true, preserveState: true });
  };

  return (
    <button
      type="button"
      onClick={handleClick}
      aria-label={`Delete ${ruleName}`}
      className={className}
    >
      <span className="material-symbols-outlined text-xl">delete</span>
    </button>
  );
}

function ActiveRuleCard({ rule, isFirst, isLast, onMove }) {
  return (
    <li className="bg-surface-container-lowest rounded-2xl shadow-sm pl-4 pr-2 pt-4 pb-2">
      <div className="flex items-start gap-3 pr-2">
        <span
          aria-label={`Priority ${rule.priority}`}
          role="img"
          className="inline-flex h-6 min-w-6 shrink-0 items-center justify-center rounded-full bg-surface-container px-1.5 text-xs font-bold tabular-nums text-on-surface-variant"
        >
          {rule.priority}
        </span>
        <h3 className="min-w-0 flex-1 font-bold text-on-surface text-base leading-6 [overflow-wrap:anywhere]">
          {rule.name}
        </h3>
      </div>
      <div className="mt-1 flex items-center justify-between gap-2">
        <span className="text-sm text-on-surface-variant">
          Times applied: <span className="font-bold tabular-nums">{rule.applicationsCount}</span>
        </span>
        <div className="flex shrink-0">
          <button
            type="button"
            disabled={isFirst}
            onClick={(event) => onMove(rule.id, -1, event.currentTarget)}
            aria-label={`Move ${rule.name} up`}
            className={`${CARD_ACTION_CLASS} text-on-surface-variant`}
          >
            <span className="material-symbols-outlined text-xl">keyboard_arrow_up</span>
          </button>
          <button
            type="button"
            disabled={isLast}
            onClick={(event) => onMove(rule.id, 1, event.currentTarget)}
            aria-label={`Move ${rule.name} down`}
            className={`${CARD_ACTION_CLASS} text-on-surface-variant`}
          >
            <span className="material-symbols-outlined text-xl">keyboard_arrow_down</span>
          </button>
          <a href={rule.editUrl} aria-label={`Edit ${rule.name}`} className={`${CARD_ACTION_CLASS} text-on-surface-variant`}>
            <span className="material-symbols-outlined text-xl">edit</span>
          </a>
        </div>
      </div>
    </li>
  );
}

function InactiveRuleCard({ rule }) {
  return (
    <li className="bg-surface-container-low rounded-2xl border border-outline-variant/50 border-dashed pl-4 pr-2 py-2 flex items-start gap-2">
      <h3 className="min-w-0 flex-1 py-2.5 font-bold text-on-surface-variant text-base leading-6 italic [overflow-wrap:anywhere]">
        {rule.name}
      </h3>
      <div className="flex shrink-0">
        <a href={rule.editUrl} aria-label={`Edit ${rule.name}`} className={`${CARD_ACTION_CLASS} text-on-surface-variant`}>
          <span className="material-symbols-outlined text-xl">edit</span>
        </a>
        <DeleteRuleButton
          deleteUrl={rule.deleteUrl}
          ruleName={rule.name}
          className={`${CARD_ACTION_CLASS} text-error`}
        />
      </div>
    </li>
  );
}

export default function RulesIndex({ activeRules, inactiveRules, newRuleUrl, reorderUrl }) {
  const [activeRulesState, setActiveRulesState] = useState(activeRules);
  const [draggingRuleId, setDraggingRuleId] = useState(null);
  const [status, setStatus] = useState(null);
  const draggedRuleIdRef = useRef(null);
  const pendingSaveRef = useRef(Promise.resolve());
  const movedButtonRef = useRef(null);
  const csrfToken =
    document.querySelector("meta[name='csrf-token']")?.getAttribute("content") || "";

  // Keep the tapped button under the finger, so tapping again moves the same rule
  // instead of the neighbour that took its place.
  useLayoutEffect(() => {
    if (!movedButtonRef.current) return;
    const { element, top } = movedButtonRef.current;
    movedButtonRef.current = null;
    window.scrollBy({ top: element.getBoundingClientRect().top - top, behavior: "instant" });
  }, [activeRulesState]);

  // One request at a time, so quick moves cannot be saved out of order.
  const persistOrder = (rules) => {
    pendingSaveRef.current = pendingSaveRef.current.then(() => saveOrder(rules));
    return pendingSaveRef.current;
  };

  const saveOrder = async (rules) => {
    const orderedIds = rules.map((rule) => rule.id);

    try {
      const response = await fetch(reorderUrl, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          Accept: "application/json",
          "X-CSRF-Token": csrfToken,
        },
        body: JSON.stringify({ ordered_ids: orderedIds }),
      });

      if (!response.ok) {
        const payload = await response.json().catch(() => ({ error: "Unexpected error" }));
        throw new Error(payload.error || "Failed to reorder rules");
      }

      setStatus({ message: "Priority order saved", type: "success" });
    } catch (error) {
      setStatus({
        message: `Could not save priority order: ${error.message}`,
        type: "error",
      });
    }
  };

  const moveRule = (ruleId, offset, button) => {
    const sourceIndex = activeRulesState.findIndex((rule) => rule.id === ruleId);
    const targetIndex = sourceIndex + offset;
    if (sourceIndex === -1 || targetIndex < 0 || targetIndex >= activeRulesState.length) return;

    const reordered = [...activeRulesState];
    const [moved] = reordered.splice(sourceIndex, 1);
    reordered.splice(targetIndex, 0, moved);
    const nextRules = withPriorities(reordered);

    movedButtonRef.current = { element: button, top: button.getBoundingClientRect().top };
    setActiveRulesState(nextRules);
    persistOrder(nextRules);
  };

  const handleDragStart = (event, ruleId) => {
    draggedRuleIdRef.current = ruleId;
    setDraggingRuleId(ruleId);
    event.dataTransfer.effectAllowed = "move";
    event.dataTransfer.setData("text/plain", ruleId);
  };

  const handleDragOver = (event, targetRuleId) => {
    event.preventDefault();
    const draggedRuleId = draggedRuleIdRef.current;

    if (!draggedRuleId || draggedRuleId === targetRuleId) return;

    const rowRect = event.currentTarget.getBoundingClientRect();
    const shouldInsertAfter = event.clientY > rowRect.top + rowRect.height / 2;

    setActiveRulesState((rules) => {
      const sourceIndex = rules.findIndex((rule) => rule.id === draggedRuleId);
      const targetIndex = rules.findIndex((rule) => rule.id === targetRuleId);

      if (sourceIndex === -1 || targetIndex === -1) return rules;

      let nextIndex = targetIndex + (shouldInsertAfter ? 1 : 0);
      if (sourceIndex < nextIndex) nextIndex -= 1;
      if (sourceIndex === nextIndex) return rules;

      const reordered = [...rules];
      const [moved] = reordered.splice(sourceIndex, 1);
      reordered.splice(nextIndex, 0, moved);

      return withPriorities(reordered);
    });
  };

  const handleDrop = async (event) => {
    event.preventDefault();
    if (!draggedRuleIdRef.current) return;
    draggedRuleIdRef.current = null;
    setDraggingRuleId(null);
    await persistOrder(activeRulesState);
  };

  const handleDragEnd = () => {
    draggedRuleIdRef.current = null;
    setDraggingRuleId(null);
  };

  return (
    <>
      <Head title="Rules" />

      {status ? (
        <div
          role="status"
          className={`fixed inset-x-4 bottom-[max(1rem,env(safe-area-inset-bottom))] z-50 pl-4 pr-1 py-1 shadow-lg md:static md:mb-6 md:px-6 md:py-4 rounded-xl flex items-center justify-between md:shadow-sm ${
            status.type === "success"
              ? "bg-secondary-container text-on-secondary-container border border-secondary/10"
              : "bg-error-container text-on-surface"
          }`}
        >
          <div className="flex min-w-0 items-center gap-3">
            <span
              className={`material-symbols-outlined ${
                status.type === "success" ? "text-secondary" : "text-error"
              }`}
            >
              {status.type === "success" ? "check_circle" : "error"}
            </span>
            <span className="min-w-0 font-medium text-sm [overflow-wrap:anywhere]">{status.message}</span>
          </div>
          <button
            type="button"
            onClick={() => setStatus(null)}
            aria-label="Dismiss"
            className="flex h-11 w-11 shrink-0 items-center justify-center md:block md:h-auto md:w-auto text-on-surface/40 hover:text-on-surface transition-colors"
          >
            <span className="material-symbols-outlined text-lg">close</span>
          </button>
        </div>
      ) : null}

      <div className="flex flex-col gap-4 md:flex-row md:items-end md:gap-0 justify-between mb-6 md:mb-8">
        <div>
          <h1 className="text-2xl md:text-4xl font-extrabold tracking-tight text-on-surface mb-1 md:mb-2">
            Automation Rules
          </h1>
          <p className="text-sm md:text-base text-on-surface-variant max-w-2xl">
            Rules are processed in the order displayed below.{" "}
            <span className="md:hidden">Use the arrows to reprioritize.</span>
            <span className="hidden md:inline">Drag to reprioritize.</span>
          </p>
        </div>
        <a
          href={newRuleUrl}
          className="inline-flex min-h-11 items-center justify-center gap-2 bg-primary text-on-primary font-bold px-5 py-3 rounded-xl shadow-sm hover:opacity-90 active:scale-95 transition-all"
        >
          <span className="material-symbols-outlined text-xl">add</span>
          New Rule
        </a>
      </div>

      {/* Active Rules */}
      <section className="mb-8 md:mb-16">
        <div className="flex items-center gap-3 mb-3 md:mb-6">
          <h2 className="text-lg font-bold text-on-surface">Active Rules</h2>
          <span className="bg-secondary-fixed text-on-secondary-fixed px-2 py-0.5 rounded-full text-[10px] font-bold uppercase tracking-wider">
            {activeRulesState.length} Total
          </span>
        </div>

        <ul className="space-y-3 md:hidden">
          {activeRulesState.map((rule, index) => (
            <ActiveRuleCard
              key={rule.id}
              rule={{ ...rule, priority: index + 1 }}
              isFirst={index === 0}
              isLast={index === activeRulesState.length - 1}
              onMove={moveRule}
            />
          ))}
        </ul>

        <div className="hidden md:block bg-surface-container-lowest rounded-2xl overflow-hidden shadow-sm">
          <table className="w-full text-left border-collapse">
            <thead>
              <tr className="bg-surface-container-low text-on-surface-variant text-[11px] font-bold uppercase tracking-widest">
                <th className="pl-6 py-4 w-12"></th>
                <th className="px-4 py-4">Rule Name</th>
                <th className="px-4 py-4">Times Applied</th>
                <th className="pr-6 py-4 text-right">Actions</th>
              </tr>
            </thead>
            <tbody
              className="divide-y divide-surface-container"
              onDrop={handleDrop}
              onDragOver={(event) => event.preventDefault()}
            >
              {activeRulesState.map((rule) => (
                <tr
                  key={rule.id}
                  draggable
                  onDragStart={(event) => handleDragStart(event, rule.id)}
                  onDragEnd={handleDragEnd}
                  onDragOver={(event) => handleDragOver(event, rule.id)}
                  className={`group hover:bg-surface-container-low transition-colors cursor-move ${
                    draggingRuleId === rule.id ? "opacity-50" : ""
                  }`}
                >
                  <td className="pl-6 py-5">
                    <span className="material-symbols-outlined text-outline-variant opacity-0 group-hover:opacity-100 transition-opacity select-none">
                      drag_indicator
                    </span>
                  </td>
                  <td className="px-4 py-5">
                    <span className="font-bold text-on-surface text-sm">{rule.name}</span>
                  </td>
                  <td className="px-4 py-5 font-medium text-sm tabular-nums text-on-surface-variant">
                    {rule.applicationsCount}
                  </td>
                  <td className="pr-6 py-5 text-right space-x-1">
                    <a
                      href={rule.editUrl}
                      aria-label={`Edit ${rule.name}`}
                      className="inline-flex p-2 hover:bg-surface-container-highest rounded-lg text-on-surface-variant hover:text-on-surface transition-all"
                    >
                      <span className="material-symbols-outlined text-xl">edit</span>
                    </a>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>

      {/* Inactive Rules */}
      {inactiveRules.length > 0 ? (
        <section className="md:opacity-60 transition-opacity md:hover:opacity-100">
          <div className="flex items-center gap-3 mb-3 md:mb-6">
            <h2 className="text-lg font-bold text-on-surface-variant">Inactive Rules</h2>
            <span className="bg-surface-container-high text-on-surface-variant px-2 py-0.5 rounded-full text-[10px] font-bold uppercase tracking-wider">
              {inactiveRules.length} Total
            </span>
          </div>

          <ul className="space-y-3 md:hidden">
            {inactiveRules.map((rule) => (
              <InactiveRuleCard key={rule.id} rule={rule} />
            ))}
          </ul>

          <div className="hidden md:block bg-surface-container-low rounded-2xl overflow-hidden border border-surface-container border-dashed">
            <table className="w-full text-left border-collapse">
              <thead>
                <tr className="text-on-surface-variant text-[11px] font-bold uppercase tracking-widest">
                  <th className="pl-6 py-4 w-12"></th>
                  <th className="px-4 py-4">Rule Name</th>
                  <th className="pr-6 py-4 text-right">Actions</th>
                </tr>
              </thead>
              <tbody>
                {inactiveRules.map((rule) => (
                  <tr key={rule.id} className="group">
                    <td className="pl-6 py-5">
                      <span className="material-symbols-outlined text-outline-variant">lock</span>
                    </td>
                    <td className="px-4 py-5">
                      <span className="font-bold text-on-surface-variant text-sm italic">
                        {rule.name}
                      </span>
                    </td>
                    <td className="flex pr-6 py-5 text-right space-x-1">
                      <a
                        href={rule.editUrl}
                        aria-label={`Edit ${rule.name}`}
                        className="inline-flex p-2 hover:bg-surface-container-highest rounded-lg text-on-surface-variant transition-all"
                      >
                        <span className="material-symbols-outlined text-xl">edit</span>
                      </a>
                      <DeleteRuleButton
                        deleteUrl={rule.deleteUrl}
                        ruleName={rule.name}
                      />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      ) : null}

      {/* Room to scroll the last card clear of the fixed status banner */}
      {status ? <div aria-hidden="true" className="h-16 md:hidden" /> : null}
    </>
  );
}
