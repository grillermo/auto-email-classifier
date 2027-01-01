import { Head } from "@inertiajs/react";
import {
  ACTION_TYPES,
  CONDITION_FIELDS,
  CONDITION_OPERATORS,
  actionRequiresLabel,
  actionRequiresScript,
  useDeleteRuleForm,
  useRulesForm,
} from "../../rules_form";

// Hidden until hover only where hovering exists, so touch devices always see it.
const REMOVE_BUTTON_CLASS =
  "h-11 w-11 items-center justify-center md:h-auto md:w-auto md:p-1.5 text-error transition-opacity focus-visible:opacity-100 md:[@media(hover:hover)]:opacity-0 md:[@media(hover:hover)]:group-hover:opacity-100 disabled:opacity-0 disabled:cursor-not-allowed";

function flattenErrorMessages(formErrors) {
  return Object.values(formErrors).flatMap((errorValue) => {
    if (errorValue == null) return [];
    if (Array.isArray(errorValue)) return errorValue.map((entry) => entry.toString());
    return [errorValue.toString()];
  });
}

function Toggle({ checked, onChange }) {
  return (
    <label className="flex min-h-11 md:min-h-0 items-center gap-2 cursor-pointer">
      <div className="relative inline-flex items-center">
        <input type="checkbox" className="sr-only peer" checked={checked} onChange={onChange} />
        <div className="w-9 h-5 bg-outline-variant peer-focus:outline-none rounded-full peer peer-checked:after:translate-x-full peer-checked:after:border-white after:content-[''] after:absolute after:top-[2px] after:left-[2px] after:bg-white after:border-gray-300 after:border after:rounded-full after:h-4 after:w-4 after:transition-all peer-checked:bg-secondary"></div>
      </div>
      <span className="text-sm md:text-xs font-medium text-on-surface-variant">Case-sensitive</span>
    </label>
  );
}

export default function RulesEdit({
  rule,
  definition,
  actionScripts = [],
  gmailLabels = [],
  updateUrl,
  submitMethod = "patch",
  deleteUrl,
  backUrl,
  previousRuleUrl = null,
  nextRuleUrl = null,
  errorMessages = [],
}) {
  const form = useRulesForm({ rule, definition, updateUrl, submitMethod });
  const deleteForm = useDeleteRuleForm({ deleteUrl });
  const combinedErrorMessages = [...errorMessages, ...flattenErrorMessages(form.errors)];
  const uniqueErrorMessages = Array.from(new Set(combinedErrorMessages.filter(Boolean)));

  const canRemoveCondition = form.data.conditions.length > 1;
  const canRemoveAction = form.data.actions.length > 1;

  return (
    <>
      <Head title={rule.id ? `Edit ${rule.name}` : "New Rule"} />

      {/* Page header */}
      <div className="flex items-center justify-between mb-5 md:mb-8">
        <div>
          <h1 className="text-2xl md:text-3xl font-extrabold tracking-tight text-on-surface">
            {rule.id ? "Rule Editor" : "New Rule"}
          </h1>
          <p className="text-sm md:text-base text-on-surface-variant mt-1">
            Configure automated logic for your incoming messages.
          </p>
        </div>
      </div>

      {uniqueErrorMessages.length > 0 ? (
        <div className="mb-4 md:mb-6 px-4 py-3 md:px-6 md:py-4 rounded-xl bg-error-container text-on-surface flex items-start gap-3">
          <span className="material-symbols-outlined text-error mt-0.5">error</span>
          <span className="text-sm">{uniqueErrorMessages.join(". ")}</span>
        </div>
      ) : null}

      <form onSubmit={(e) => e.preventDefault()} className="space-y-4 md:space-y-8 pb-[calc(5rem+env(safe-area-inset-bottom))] md:pb-28">

        {/* Basics */}
        <section className="bg-surface-container-lowest p-4 md:p-8 rounded-2xl shadow-sm">
          <div className="flex items-center gap-3 mb-4 md:mb-6">
            <span className="material-symbols-outlined text-primary">info</span>
            <h2 className="text-lg md:text-xl font-bold text-on-surface">Basics</h2>
          </div>
          <div className="grid grid-cols-2 md:grid-cols-12 gap-4 md:gap-6">
            <div className="col-span-2 md:col-span-8">
              <label className="block text-sm font-semibold text-on-surface-variant mb-2">
                Rule Name
              </label>
              <input
                type="text"
                required
                value={form.data.name}
                onChange={(event) => form.setName(event.target.value)}
                placeholder="e.g., Forward Invoices to Finance"
                className="w-full bg-surface-container-low border-0 border-b-2 border-outline-variant focus:border-primary focus:ring-0 px-3 md:px-4 py-3 rounded-t-lg transition-colors text-on-surface"
              />
            </div>
            <div className="md:col-span-2">
              <label className="block text-sm font-semibold text-on-surface-variant mb-2">
                Priority
              </label>
              <input
                type="number"
                inputMode="numeric"
                min="1"
                required
                value={form.data.priority}
                onChange={(event) => form.setPriority(event.target.value)}
                className="w-full bg-surface-container-low border-0 border-b-2 border-outline-variant focus:border-primary focus:ring-0 px-3 md:px-4 py-3 rounded-t-lg transition-colors text-on-surface"
              />
            </div>
            <div className="md:col-span-2 flex items-end pb-0.5 md:pb-3">
              <label className="flex min-h-11 md:min-h-0 items-center gap-3 cursor-pointer group">
                <input
                  type="checkbox"
                  checked={form.data.active}
                  onChange={(event) => form.setActive(event.target.checked)}
                  className="w-5 h-5 rounded border-outline-variant text-primary focus:ring-primary"
                />
                <span className="text-sm font-semibold text-on-surface-variant group-hover:text-on-surface">
                  Active
                </span>
              </label>
            </div>
          </div>
        </section>

        {/* Conditions Builder */}
        <section className="bg-surface-container-lowest p-4 md:p-8 rounded-2xl shadow-sm">
          <div className="flex flex-col md:flex-row md:items-center justify-between gap-4 mb-4 md:mb-8">
            <div className="flex items-center gap-3">
              <span className="material-symbols-outlined text-primary">filter_list</span>
              <h2 className="text-lg md:text-xl font-bold text-on-surface">Conditions Builder</h2>
            </div>
            <div className="flex md:inline-flex bg-surface-container-low p-1 rounded-xl">
              <button
                type="button"
                aria-pressed={form.data.matchMode === "all"}
                onClick={() => form.setMatchMode("all")}
                className={`flex-1 md:flex-none min-h-11 md:min-h-0 px-2 md:px-4 py-1.5 text-sm font-semibold rounded-lg transition-colors ${
                  form.data.matchMode === "all"
                    ? "bg-white shadow-sm text-on-surface"
                    : "text-on-surface-variant hover:text-on-surface"
                }`}
              >
                Match all<span className="hidden md:inline">&nbsp;conditions</span>
              </button>
              <button
                type="button"
                aria-pressed={form.data.matchMode === "any"}
                onClick={() => form.setMatchMode("any")}
                className={`flex-1 md:flex-none min-h-11 md:min-h-0 px-2 md:px-4 py-1.5 text-sm font-semibold rounded-lg transition-colors ${
                  form.data.matchMode === "any"
                    ? "bg-white shadow-sm text-on-surface"
                    : "text-on-surface-variant hover:text-on-surface"
                }`}
              >
                Match any<span className="hidden md:inline">&nbsp;condition</span>
              </button>
            </div>
          </div>

          <div className="space-y-4">
            {form.data.conditions.map((condition, index) => (
              <div
                key={`condition-${index}`}
                className="grid grid-cols-2 items-center gap-2 md:flex md:gap-4 bg-surface-container-low/50 p-3 md:p-4 rounded-xl group"
              >
                <div className="w-full md:w-1/4">
                  <select
                    value={condition.field}
                    onChange={(event) => form.updateCondition(index, "field", event.target.value)}
                    className="w-full bg-white border-0 text-base md:text-sm py-2.5 px-3 rounded-lg focus:ring-2 focus:ring-primary/20 text-on-surface"
                  >
                    {CONDITION_FIELDS.map(({ value, label }) => (
                      <option key={value} value={value}>
                        {label}
                      </option>
                    ))}
                  </select>
                </div>
                <div className="w-full md:w-1/4">
                  <select
                    value={condition.operator}
                    onChange={(event) =>
                      form.updateCondition(index, "operator", event.target.value)
                    }
                    className="w-full bg-white border-0 text-base md:text-sm py-2.5 px-3 rounded-lg focus:ring-2 focus:ring-primary/20 text-on-surface"
                  >
                    {CONDITION_OPERATORS.map(({ value, label }) => (
                      <option key={value} value={value}>
                        {label}
                      </option>
                    ))}
                  </select>
                </div>
                <div className="col-span-2 w-full md:flex-1">
                  <input
                    type="text"
                    value={condition.value}
                    required
                    onChange={(event) => form.updateCondition(index, "value", event.target.value)}
                    placeholder="Value..."
                    className="w-full bg-white border-0 text-base md:text-sm py-2.5 px-3 rounded-lg focus:ring-2 focus:ring-primary/20 text-on-surface"
                  />
                </div>
                <div className="col-span-2 flex items-center justify-between gap-4">
                  <Toggle
                    checked={condition.caseSensitive}
                    onChange={(event) =>
                      form.updateCondition(index, "caseSensitive", event.target.checked)
                    }
                  />
                  <button
                    type="button"
                    onClick={() => form.removeCondition(index)}
                    disabled={!canRemoveCondition}
                    className={`${canRemoveCondition ? "flex" : "hidden"} md:block ${REMOVE_BUTTON_CLASS}`}
                    aria-label="Remove condition"
                  >
                    <span className="material-symbols-outlined text-lg">delete</span>
                  </button>
                </div>
              </div>
            ))}

            <button
              type="button"
              onClick={form.addCondition}
              className="flex items-center gap-2 text-sm font-bold text-primary hover:bg-primary-container/20 min-h-11 md:min-h-0 px-2 md:px-4 py-2 rounded-lg transition-colors mt-2"
            >
              <span className="material-symbols-outlined text-lg">add_circle</span>
              Add Condition
            </button>
          </div>
        </section>

        {/* Actions Builder */}
        <section className="bg-surface-container-lowest p-4 md:p-8 rounded-2xl shadow-sm">
          <div className="flex items-center gap-3 mb-4 md:mb-8">
            <span className="material-symbols-outlined text-primary">bolt</span>
            <h2 className="text-lg md:text-xl font-bold text-on-surface">Actions Builder</h2>
          </div>

          <div className="space-y-4">
            {form.data.actions.map((action, index) => {
              const requiresLabel = actionRequiresLabel(action.type);
              const requiresScript = actionRequiresScript(action.type);
              const scriptOptions = action.script && !actionScripts.includes(action.script)
                ? [action.script, ...actionScripts]
                : actionScripts;
              return (
                <div
                  key={`action-${index}`}
                  className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-2 md:flex md:gap-4 bg-surface-container-low/50 p-3 md:p-4 rounded-xl group"
                >
                  <div className={`${canRemoveAction ? "" : "col-span-2"} w-full md:w-1/3`}>
                    <select
                      value={action.type}
                      onChange={(event) => form.updateAction(index, "type", event.target.value)}
                      className="w-full bg-white border-0 text-base md:text-sm py-2.5 px-3 rounded-lg focus:ring-2 focus:ring-primary/20 text-on-surface"
                    >
                      {ACTION_TYPES.map(({ value, label }) => (
                        <option key={value} value={value}>
                          {label}
                        </option>
                      ))}
                    </select>
                  </div>
                  <div
                    className={`${
                      requiresLabel || requiresScript ? "" : "hidden md:block"
                    } col-span-2 row-start-2 w-full md:flex-1`}
                  >
                    {requiresScript ? (
                      <select
                        value={action.script}
                        onChange={(event) => form.updateAction(index, "script", event.target.value)}
                        required
                        disabled={scriptOptions.length === 0}
                        className="w-full bg-white border-0 text-base md:text-sm py-2.5 px-3 rounded-lg focus:ring-2 focus:ring-primary/20 text-on-surface"
                      >
                        <option value="" disabled>
                          {scriptOptions.length > 0 ? "Select script..." : "No executable scripts found"}
                        </option>
                        {scriptOptions.map((script) => (
                          <option key={script} value={script}>
                            {script}
                          </option>
                        ))}
                      </select>
                    ) : requiresLabel && gmailLabels.length > 0 ? (
                      <select
                        value={action.label}
                        onChange={(event) => form.updateAction(index, "label", event.target.value)}
                        required
                        className="w-full bg-white border-0 text-base md:text-sm py-2.5 px-3 rounded-lg focus:ring-2 focus:ring-primary/20 text-on-surface"
                      >
                        <option value="" disabled>Select label...</option>
                        {gmailLabels.map((name) => (
                          <option key={name} value={name}>{name}</option>
                        ))}
                      </select>
                    ) : (
                      <input
                        type="text"
                        value={action.label}
                        onChange={(event) => form.updateAction(index, "label", event.target.value)}
                        required={requiresLabel}
                        disabled={!requiresLabel}
                        placeholder="Label name..."
                        className={`w-full bg-white border-0 text-base md:text-sm py-2.5 px-3 rounded-lg focus:ring-2 focus:ring-primary/20 text-on-surface ${
                          !requiresLabel ? "opacity-40 cursor-not-allowed" : ""
                        }`}
                      />
                    )}
                  </div>
                  <button
                    type="button"
                    onClick={() => form.removeAction(index)}
                    disabled={!canRemoveAction}
                    className={`${canRemoveAction ? "flex" : "hidden"} md:block col-start-2 row-start-1 ${REMOVE_BUTTON_CLASS}`}
                    aria-label="Remove action"
                  >
                    <span className="material-symbols-outlined text-lg">delete</span>
                  </button>
                </div>
              );
            })}

            <button
              type="button"
              onClick={form.addAction}
              className="flex items-center gap-2 text-sm font-bold text-primary hover:bg-primary-container/20 min-h-11 md:min-h-0 px-2 md:px-4 py-2 rounded-lg transition-colors mt-2"
            >
              <span className="material-symbols-outlined text-lg">add_circle</span>
              Add Action
            </button>
          </div>
        </section>
      </form>

      {/* Sticky footer */}
      <div className="fixed bottom-0 left-0 right-0 bg-white border-t border-surface-container-high pt-2 pb-[max(0.5rem,env(safe-area-inset-bottom))] pl-[max(0.5rem,env(safe-area-inset-left))] pr-[max(0.5rem,env(safe-area-inset-right))] md:pt-4 md:pb-[max(1rem,env(safe-area-inset-bottom))] md:pl-[max(1.5rem,env(safe-area-inset-left))] md:pr-[max(1.5rem,env(safe-area-inset-right))] z-50">
        <div className="max-w-7xl mx-auto flex max-[359px]:flex-wrap items-center justify-between">
          <a
            href={backUrl}
            className="flex h-11 w-11 shrink-0 md:shrink items-center justify-center gap-2 md:h-auto md:w-auto text-on-surface-variant hover:text-on-surface font-semibold md:px-4 md:py-2.5 rounded-xl hover:bg-surface-container transition-colors"
            aria-label="Discard Changes"
            title="Discard Changes"
          >
            <span className="material-symbols-outlined text-xl">close</span>
            <span className="hidden md:inline">Discard Changes</span>
          </a>
          <div className="flex flex-1 md:flex-initial items-center gap-1 md:gap-3">
            <div className="flex items-center md:gap-2 mr-auto md:mr-2">
              {previousRuleUrl ? (
                <a
                  href={previousRuleUrl}
                  className="flex items-center justify-center w-11 h-11 rounded-xl text-on-surface-variant hover:text-on-surface hover:bg-surface-container transition-colors"
                  aria-label="Previous rule"
                  title="Previous rule"
                >
                  <span className="material-symbols-outlined text-xl">keyboard_arrow_up</span>
                </a>
              ) : (
                <span
                  className="flex items-center justify-center w-11 h-11 rounded-xl text-on-surface-variant/40 cursor-not-allowed"
                  aria-label="No previous rule"
                  title="No previous rule"
                >
                  <span className="material-symbols-outlined text-xl">keyboard_arrow_up</span>
                </span>
              )}
              {nextRuleUrl ? (
                <a
                  href={nextRuleUrl}
                  className="flex items-center justify-center w-11 h-11 rounded-xl text-on-surface-variant hover:text-on-surface hover:bg-surface-container transition-colors"
                  aria-label="Next rule"
                  title="Next rule"
                >
                  <span className="material-symbols-outlined text-xl">keyboard_arrow_down</span>
                </a>
              ) : (
                <span
                  className="flex items-center justify-center w-11 h-11 rounded-xl text-on-surface-variant/40 cursor-not-allowed"
                  aria-label="No next rule"
                  title="No next rule"
                >
                  <span className="material-symbols-outlined text-xl">keyboard_arrow_down</span>
                </span>
              )}
            </div>
            {deleteUrl ? (
              <button
                type="button"
                disabled={form.processing || deleteForm.processing}
                onClick={() => {
                  if (confirm("Delete this rule?")) {
                    deleteForm.destroy();
                  }
                }}
                aria-label="Delete rule"
                title="Delete rule"
                className="flex h-11 w-11 shrink-0 md:shrink items-center justify-center md:block md:h-auto md:w-auto text-error font-bold md:px-6 md:py-2.5 rounded-xl hover:bg-error-container transition-colors disabled:opacity-70 disabled:cursor-not-allowed"
              >
                <span className="material-symbols-outlined text-xl md:!hidden">delete</span>
                <span className="hidden md:inline">Delete</span>
              </button>
            ) : null}
            <button
              type="button"
              disabled={form.processing}
              onClick={() => form.submit("save")}
              className="bg-surface-container-highest text-on-surface text-[13px] md:text-base whitespace-nowrap md:whitespace-normal font-bold h-11 md:h-auto px-2.5 min-[390px]:px-4 md:px-6 md:py-2.5 rounded-xl hover:bg-surface-container-high transition-colors disabled:opacity-70 disabled:cursor-not-allowed"
            >
              Save
            </button>
            <button
              type="button"
              disabled={form.processing}
              onClick={() => form.submit("save_and_apply")}
              className="bg-primary text-on-primary text-[13px] md:text-base whitespace-nowrap md:whitespace-normal font-bold h-11 md:h-auto px-2.5 min-[390px]:px-3 md:px-8 md:py-2.5 rounded-xl shadow-lg hover:opacity-90 active:scale-95 transition-all disabled:opacity-70 disabled:cursor-not-allowed"
            >
              <span className="md:hidden">Save &amp; Apply</span>
              <span className="hidden md:inline">Save and Apply Now</span>
            </button>
          </div>
        </div>
      </div>
    </>
  );
}
