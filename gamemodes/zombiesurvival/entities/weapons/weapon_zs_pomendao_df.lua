AddCSLuaFile()

SWEP.Base = "weapon_zs_swissarmyknife"
SWEP.PrintName = ""..translate.Get("weapon_zs_pomendao")

if CLIENT then
    SWEP.ViewModelFlip = false
    SWEP.ViewModelFOV = 80
    SWEP.ViewModelBoneMods = {}

    function SWEP:PreDrawViewModel(vm)
    end
end

SWEP.ViewModel = "models/deltaforce/observer_dev/v_observer_v1.mdl"
SWEP.WorldModel = "models/deltaforce/observer_dev/w_observer_v1.mdl"
SWEP.UseHands = true

SWEP.MeleeDamage = 36
SWEP.OriginalMeleeDamage = SWEP.MeleeDamage
SWEP.Primary.Delay = 0.616
SWEP.AllowQualityWeapons = false
SWEP.NoDeploySpeedChange = true

local RaiseASounds = {
    "deltaforce/observer_dev/541651994.wav",
    "deltaforce/observer_dev/372174829.wav",
    "deltaforce/observer_dev/653026246.wav",
}

local RaiseBSounds = {
    "deltaforce/observer_dev/1008552926.wav",
    "deltaforce/observer_dev/78433973.wav",
    "deltaforce/observer_dev/669814127.wav",
}

local SwingAnimations = {
    {
        seq = "melee",
        delay = 0.616,
        comboTime = 1.95,
        sounds = {
            "deltaforce/observer_dev/96373894.wav",
            "deltaforce/observer_dev/510034899.wav",
            "deltaforce/observer_dev/60783817.wav",
            "deltaforce/observer_dev/867842966.wav",
            "deltaforce/observer_dev/236330229.wav",
            "deltaforce/observer_dev/846828937.wav",
        }
    },
    {
        seq = "fire_02",
        delay = 0.833,
        comboTime = 2.13333,
        sounds = {
            "deltaforce/observer_dev/821442267.wav",
            "deltaforce/observer_dev/920299269.wav",
            "deltaforce/observer_dev/1022576498.wav",
            "deltaforce/observer_dev/49950542.wav",
            "deltaforce/observer_dev/883801014.wav",
            "deltaforce/observer_dev/113817257.wav",
        }
    },
    {
        seq = "fire_03",
        delay = 0.850,
        comboTime = 2.01667,
        sounds = {
            "deltaforce/observer_dev/894319886.wav",
            "deltaforce/observer_dev/793276929.wav",
            "deltaforce/observer_dev/1016128123.wav",
            "deltaforce/observer_dev/409887722.wav",
            "deltaforce/observer_dev/336677718.wav",
            "deltaforce/observer_dev/18890860.wav",
        }
    },
}

SWEP.HitAnim = nil
SWEP.MissAnim = nil

local InspectSound = "deltaforce/observer_dev/402431979.wav"

function SWEP:PlayVMSequence(seqName)
    local owner = self:GetOwner()
    if not IsValid(owner) then return 0 end

    local vm = owner:GetViewModel()
    if not IsValid(vm) then return 0 end

    local seq = vm:LookupSequence(seqName)
    if seq and seq >= 0 then
        vm:SendViewModelMatchingSequence(seq)
        vm:SetCycle(0)
        return vm:SequenceDuration(seq) or 0
    end

    return 0
end

function SWEP:Initialize()
    self.BaseClass.Initialize(self)
    self:SetDeploySpeed(8)
end

function SWEP:DoMeleeAttackAnim()
    local owner = self:GetOwner()
    owner:DoAttackEvent()
    self:StopSound(InspectSound)

    local now = CurTime()
    local idx = (now <= (self.ObserverComboExpire or 0)) and (self.ObserverSwingIndex or 0) or 0
    idx = (idx % #SwingAnimations) + 1
    self.ObserverSwingIndex = idx

    local entry = SwingAnimations[idx]
    self.ObserverComboExpire = now + entry.comboTime

    local armdelay = owner.GetMeleeSpeedMul and owner:GetMeleeSpeedMul() or 1
    self:SetNextPrimaryFire(now + entry.delay * armdelay)

    local dur = self:PlayVMSequence(entry.seq)
    self.ObserverIdleAt = now + (dur > 0 and dur or entry.comboTime)
    self.IdleAnimation = nil
end

function SWEP:Think()
    if self.ObserverIdleAt and self.ObserverIdleAt <= CurTime() then
        self.ObserverIdleAt = nil
        self:PlayVMSequence("idle")
    end

    -- 阻止基类用 C++ SequenceDuration()==0 的结果覆盖待机动画
    self.IdleAnimation = nil
    return self.BaseClass.Think(self)
end

function SWEP:Deploy()
    local owner = self:GetOwner()
    gamemode.Call("WeaponDeployed", owner, self)
    self:SetDeploySpeed(8)

    local useAlt = math.random() < 0.9
    local dur = self:PlayVMSequence(useAlt and "draw_alt" or "draw")

    if IsFirstTimePredicted() then
        local sounds = useAlt and RaiseBSounds or RaiseASounds
        self:EmitSound(sounds[math.random(#sounds)])
    end

    local readyAt = CurTime() + 0.15
    self:SetNextPrimaryFire(readyAt)
    if IsValid(owner) and owner.SetNextAttack then
        owner:SetNextAttack(readyAt)
    end

    self.ObserverIdleAt = CurTime() + (dur > 0 and dur or 1.05)
    self.IdleAnimation = nil
    self.ObserverSwingIndex = 0
    self.ObserverComboExpire = 0

    return true
end

function SWEP:Holster()
    self:StopSound(InspectSound)
    return self.BaseClass.Holster(self)
end

-- 移除格挡，改为 R 键播放监视动画
function SWEP:IsBlocking()
    return false
end

function SWEP:IsDefending()
    return false
end

function SWEP:Reload()
    if self:IsSwinging() then return false end

    local owner = self:GetOwner()
    if not IsValid(owner) then return false end
    if owner:IsPlayer() and not owner:KeyPressed(IN_RELOAD) then return false end
    if CurTime() < (self.NextInspect or 0) then return false end

    self.NextInspect = CurTime() + 0.4
    local dur = self:PlayVMSequence("inspect")
    self.ObserverIdleAt = CurTime() + (dur > 0 and dur or 14.2)
    self.IdleAnimation = nil

    if IsFirstTimePredicted() then
        self:StopSound(InspectSound)
        self:EmitSound(InspectSound)
    end

    return false
end

function SWEP:PlaySwingSound()
    local entry = SwingAnimations[self.ObserverSwingIndex] or SwingAnimations[1]
    local sounds = entry.sounds
    if IsFirstTimePredicted() then
        self:EmitSound(sounds[math.random(#sounds)])
    end
end

function SWEP:PlayHitSound()
    self:PlaySwingSound()
    if IsFirstTimePredicted() then
        self:EmitSound("Weapon_Crowbar.Melee_Hit", 65, 100, 0.5)
    end
end

function SWEP:PlayHitFleshSound()
    self:PlaySwingSound()
    if IsFirstTimePredicted() then
        self:EmitSound("physics/flesh/flesh_impact_bullet1.wav", 65, 100, 0.65)
    end
end

function SWEP:OnMeleeHit(hitent, hitflesh, tr)
    if hitent:IsPlayer() then
        self.MeleeDamage = 18  -- 原为 3（6倍）
    else
        self.MeleeDamage = 390  -- 原为 65（6倍）
    end
end
