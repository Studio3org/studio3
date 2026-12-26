import React, { useState } from 'react';
import { X, Search, Check, Plus } from 'lucide-react';
import { requestTerm } from '../../services/catalogApi';

/**
 * A list to pick from. `ownLabel` (materials only) offers the typed text as the artist's own
 * entry when it isn't exactly on the list; `footer` goes under the list (the "Let us know" link).
 */
export function OptionPickerOverlay({
  title,
  subtitle,
  searchHint,
  options,
  selectedIds = [],
  isMulti = false,
  maxSelections,
  ownLabel,
  footer,
  onClose,
  onSave,
}) {
  const [search, setSearch] = useState('');
  const [selected, setSelected] = useState(new Set(selectedIds));
  // Own entries picked here or before (they aren't on the list, so they'd otherwise not show).
  const [own, setOwn] = useState(() =>
    selectedIds.filter((id) => !options.some((o) => o.id === id)).map((id) => ({ id, name: id })),
  );

  const query = search.trim();
  const all = [...own, ...options];
  const filteredOptions = all.filter((opt) => opt.name.toLowerCase().includes(query.toLowerCase()));
  const offerOwn = Boolean(ownLabel) && query && !all.some((o) => o.name.toLowerCase() === query.toLowerCase());

  const addOwn = () => {
    setOwn((prev) => [{ id: query, name: query }, ...prev]);
    setSelected((prev) => new Set([...prev, query]));
    setSearch('');
  };

  const handleToggle = (id) => {
    if (isMulti) {
      const next = new Set(selected);
      if (next.has(id)) {
        next.delete(id);
      } else {
        if (maxSelections && next.size >= maxSelections) return;
        next.add(id);
      }
      setSelected(next);
    } else {
      setSelected(new Set([id]));
    }
  };

  const handleDone = () => {
    onSave(Array.from(selected));
    onClose();
  };

  return (
    <div style={{ position: 'fixed', inset: 0, zIndex: 400, display: 'flex', alignItems: 'center', justifyContent: 'center' }}>
      <div onClick={onClose} style={{ position: 'absolute', inset: 0, background: 'rgba(35,31,27,0.5)', backdropFilter: 'blur(4px)' }} />
      <div
        style={{
          position: 'relative',
          width: 'min(440px, 92vw)',
          maxHeight: 'min(600px, 85vh)',
          borderRadius: 'var(--radius-lg)',
          boxShadow: 'var(--shadow-modal)',
          background: 'var(--cream-bg)',
          display: 'flex',
          flexDirection: 'column',
          overflow: 'hidden',
          padding: 20,
        }}
      >
        {/* Header */}
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 12 }}>
          <div>
            <h3 style={{ fontFamily: 'var(--font-inter)', fontSize: 17, fontWeight: 500, color: 'var(--cream-text)' }}>{title}</h3>
            {subtitle && <p style={{ fontFamily: 'var(--font-inter)', fontSize: 12, color: 'var(--cream-text-secondary)' }}>{subtitle}</p>}
          </div>
          <button onClick={onClose} aria-label="Close" style={{ padding: 6, color: 'var(--cream-text)' }}>
            <X size={18} strokeWidth={2} />
          </button>
        </div>

        {/* Search Bar */}
        {searchHint && (
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: 8,
              padding: '0 12px',
              height: 40,
              borderRadius: 10,
              background: 'var(--cream-bg-detail)',
              border: '1px solid rgba(35,31,27,0.12)',
              marginBottom: 14,
            }}
          >
            <Search size={16} color="var(--cream-text-secondary)" />
            <input
              type="text"
              placeholder={searchHint}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              style={{
                flex: 1,
                background: 'transparent',
                border: 'none',
                outline: 'none',
                fontFamily: 'var(--font-inter)',
                fontSize: 14,
                color: 'var(--cream-text)',
              }}
            />
          </div>
        )}

        {/* Options List */}
        <div style={{ flex: 1, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 6, paddingRight: 4 }}>
          {offerOwn && (
            <button
              onClick={addOwn}
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 8,
                padding: '12px 14px',
                borderRadius: 10,
                border: '1px dashed var(--cream-divider)',
                textAlign: 'left',
                fontFamily: 'var(--font-inter)',
                fontSize: 14,
                color: 'var(--cream-text)',
              }}
            >
              <Plus size={16} strokeWidth={2} />
              {ownLabel(query)}
            </button>
          )}
          {filteredOptions.length === 0 && !offerOwn ? (
            <div style={{ padding: 24, textAlign: 'center', fontFamily: 'var(--font-inter)', fontSize: 13, color: 'var(--cream-text-secondary)' }}>
              No options found
            </div>
          ) : (
            filteredOptions.map((opt) => {
              const isSelected = selected.has(opt.id);
              return (
                <button
                  key={opt.id}
                  onClick={() => handleToggle(opt.id)}
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    padding: '12px 14px',
                    borderRadius: 10,
                    background: isSelected ? 'rgba(35,31,27,0.06)' : 'transparent',
                    border: '1px solid',
                    borderColor: isSelected ? 'var(--cream-text)' : 'transparent',
                    textAlign: 'left',
                  }}
                >
                  <span style={{ fontFamily: 'var(--font-inter)', fontSize: 14, fontWeight: isSelected ? 500 : 400, color: 'var(--cream-text)' }}>
                    {opt.name}
                  </span>
                  {isSelected && <Check size={16} color="var(--cream-text)" strokeWidth={2.5} />}
                </button>
              );
            })
          )}
          {footer}
        </div>

        {/* Confirm Button */}
        <div style={{ marginTop: 16, paddingTop: 12, borderTop: '1px solid var(--cream-divider)' }}>
          <button
            onClick={handleDone}
            style={{
              width: '100%',
              height: 42,
              borderRadius: 8,
              background: 'var(--cream-cta-fill)',
              color: 'var(--cream-text-inverse)',
              fontFamily: 'var(--font-geist)',
              fontSize: 15,
              fontWeight: 500,
            }}
          >
            Apply Selection
          </button>
        </div>
      </div>
    </div>
  );
}

/**
 * "Can't find it? Let us know." under the Medium and Style lists: sends the missing term to the
 * Studio 3 team. It doesn't add it to the list.
 */
export function TermRequestLink({ list, maxLength = 60 }) {
  const [open, setOpen] = useState(false);
  const [term, setTerm] = useState('');
  const [state, setState] = useState({ sending: false, sent: false, error: '' });
  const noun = { medium: 'medium', style: 'style', material: 'material' }[list] || 'term';
  const text = { fontFamily: 'var(--font-inter)', fontSize: 13, color: 'var(--cream-text-secondary)' };

  const send = async () => {
    if (!term.trim() || state.sending) return;
    setState({ sending: true, sent: false, error: '' });
    try {
      await requestTerm(list, term);
      setState({ sending: false, sent: true, error: '' });
    } catch (e) {
      setState({ sending: false, sent: false, error: e?.message || "Couldn't send it. Try again." });
    }
  };

  if (state.sent) return <p style={{ ...text, padding: '12px 2px' }}>Thanks. We'll take a look.</p>;
  if (!open) {
    return (
      <button onClick={() => setOpen(true)} style={{ ...text, textDecoration: 'underline', textAlign: 'left', padding: '12px 2px' }}>
        Can't find it? Let us know.
      </button>
    );
  }
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 6, padding: '12px 2px' }}>
      <label htmlFor={`term-request-${list}`} style={text}>
        Tell us the {noun} you couldn't find. We'll look at adding it to the list.
      </label>
      <div style={{ display: 'flex', gap: 8 }}>
        <input
          id={`term-request-${list}`}
          type="text"
          value={term}
          maxLength={maxLength}
          autoFocus
          onChange={(e) => setTerm(e.target.value)}
          onKeyDown={(e) => e.key === 'Enter' && send()}
          style={{
            flex: 1,
            height: 36,
            padding: '0 10px',
            borderRadius: 8,
            border: '1px solid rgba(35,31,27,0.2)',
            background: 'var(--cream-bg-detail)',
            fontFamily: 'var(--font-inter)',
            fontSize: 14,
            color: 'var(--cream-text)',
          }}
        />
        <button
          onClick={send}
          disabled={!term.trim() || state.sending}
          style={{
            padding: '0 14px',
            borderRadius: 8,
            background: 'var(--cream-cta-fill)',
            color: 'var(--cream-text-inverse)',
            fontFamily: 'var(--font-inter)',
            fontSize: 14,
            opacity: !term.trim() || state.sending ? 0.5 : 1,
          }}
        >
          {state.sending ? 'Sending…' : 'Send'}
        </button>
      </div>
      {state.error && <p style={{ ...text, color: 'var(--cream-error, #b3261e)' }}>{state.error}</p>}
    </div>
  );
}
