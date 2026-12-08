-- SPDX-License-Identifier: GPL-3.0-only
-- QuestTogether Apart: our slash commands are /qta and /qtad. Help, tips and
-- messages name /qt and /qtd in every language, so translated text is
-- corrected as it is shown. Loaded right after Localization.lua.
local _, namespace = ...
local TranslateForLocale = namespace.TranslateForLocale

function namespace.TranslateForLocale(text, selected)
	local translated = TranslateForLocale(text, selected)
	if type(translated) ~= "string" or not translated:find("/qt", 1, true) then return translated end
	return (translated:gsub("/qtd%f[^%w]", "/qtad"):gsub("/qt%f[^%w]", "/qta"))
end
