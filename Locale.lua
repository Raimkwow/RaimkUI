local RUI = RaimkUI
-- The few words RaimkUI writes inside Blizzard's own windows, in the client's language.
-- The options panel is in English for everyone.
local TEXTS = {
    enUS = {
        noEnchant = "Not enchanted",
        teleport = "Click to teleport",
        teleportCooldown = "Teleport ready in %s",
        teleportLocked = "Teleport locked: complete this dungeon in time at +10",
        teleportCombat = "Teleport: not available in combat",
    },
    esES = {
        noEnchant = "Sin encantar",
        teleport = "Haz clic para teletransportarte",
        teleportCooldown = "Teletransporte listo en %s",
        teleportLocked = "Teletransporte bloqueado: completa esta mazmorra a tiempo en +10",
        teleportCombat = "Teletransporte: no disponible en combate",
    },
    deDE = {
        noEnchant = "Nicht verzaubert",
        teleport = "Klicken, um dich zu teleportieren",
        teleportCooldown = "Teleport bereit in %s",
        teleportLocked = "Teleport gesperrt: Schließe diesen Dungeon auf +10 rechtzeitig ab",
        teleportCombat = "Teleport: im Kampf nicht verfügbar",
    },
    frFR = {
        noEnchant = "Non enchanté",
        teleport = "Cliquez pour vous téléporter",
        teleportCooldown = "Téléportation prête dans %s",
        teleportLocked = "Téléportation verrouillée : terminez ce donjon à temps en +10",
        teleportCombat = "Téléportation : indisponible en combat",
    },
    itIT = {
        noEnchant = "Non incantato",
        teleport = "Clicca per teletrasportarti",
        teleportCooldown = "Teletrasporto pronto tra %s",
        teleportLocked = "Teletrasporto bloccato: completa questa spedizione in tempo a +10",
        teleportCombat = "Teletrasporto: non disponibile in combattimento",
    },
    ptBR = {
        noEnchant = "Sem encantamento",
        teleport = "Clique para se teleportar",
        teleportCooldown = "Teleporte pronto em %s",
        teleportLocked = "Teleporte bloqueado: complete esta masmorra no tempo em +10",
        teleportCombat = "Teleporte: indisponível em combate",
    },
    ruRU = {
        noEnchant = "Не зачаровано",
        teleport = "Щелкните, чтобы телепортироваться",
        teleportCooldown = "Телепорт будет готов через %s",
        teleportLocked = "Телепорт закрыт: пройдите это подземелье вовремя на +10",
        teleportCombat = "Телепорт недоступен в бою",
    },
    koKR = {
        noEnchant = "마법부여 없음",
        teleport = "클릭하여 순간이동",
        teleportCooldown = "순간이동 재사용 대기시간: %s",
        teleportLocked = "순간이동 잠김: 이 던전을 +10에서 제한 시간 내에 완료하세요",
        teleportCombat = "순간이동: 전투 중에는 사용할 수 없음",
    },
    zhCN = {
        noEnchant = "未附魔",
        teleport = "点击传送",
        teleportCooldown = "传送冷却时间：%s",
        teleportLocked = "传送未解锁：限时完成+10层该地下城",
        teleportCombat = "战斗中无法传送",
    },
    zhTW = {
        noEnchant = "未附魔",
        teleport = "點擊傳送",
        teleportCooldown = "傳送冷卻時間：%s",
        teleportLocked = "傳送未解鎖：限時完成+10層該地城",
        teleportCombat = "戰鬥中無法傳送",
    },
}
TEXTS.esMX = TEXTS.esES

RUI.L = setmetatable(TEXTS[GetLocale()] or {}, { __index = TEXTS.enUS })
