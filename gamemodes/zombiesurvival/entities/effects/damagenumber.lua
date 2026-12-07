EFFECT.LifeTime = 3

local TEXT_ALIGN_CENTER = TEXT_ALIGN_CENTER
local TEXT_ALIGN_BOTTOM = TEXT_ALIGN_BOTTOM
local draw = draw
local cam = cam

local Particles = {}
local MAX_DAMAGE_PARTICLES = 128
local sharedEmitter = nil

local col = Color(220, 0, 0)
local colprop = Color(220, 220, 0)
hook.Add("PostDrawTranslucentRenderables", "DrawDamage", function()
    local count = #Particles
    if count == 0 then return end

    local curtime = CurTime()

    local ang = EyeAngles()
    ang:RotateAroundAxis(ang:Up(), -90)
    ang:RotateAroundAxis(ang:Forward(), 90)

    local throughWalls = GAMEMODE and GAMEMODE.DamageNumberThroughWalls or false
    local scale = 0.1 * (GAMEMODE and GAMEMODE.DamageNumberScale or 1)
    if throughWalls then
        cam.IgnoreZ(true)
    end

    -- 边绘制边原地压实，立刻回收过期粒子，避免持续交火期数组只增不减
    local writeIdx = 0
    for i = 1, count do
        local particle = Particles[i]
        if particle and particle.DieTime and curtime < particle.DieTime then
            writeIdx = writeIdx + 1
            if writeIdx ~= i then
                Particles[writeIdx] = particle
            end

            local c = particle.Type == 1 and colprop or col
            c.a = math.Clamp(particle.DieTime - curtime, 0, 1) * 220

            cam.Start3D2D(particle:GetPos(), ang, scale)
                draw.SimpleText(particle.Amount, "ZS3D2DFont2", 0, 0, c, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
            cam.End3D2D()
        end
    end

    for i = writeIdx + 1, count do
        Particles[i] = nil
    end

    if throughWalls then
        cam.IgnoreZ(false)
    end
end)
local gravity = Vector(0, 0, -500)
function EFFECT:Init(data)
    local pos = data:GetOrigin()
    local amount = data:GetMagnitude()
    local Type = data:GetScale()
    
    -- 检查并设置DamageNumberSpeed的默认值
    local velscal = GAMEMODE and GAMEMODE.DamageNumberSpeed or 1

    local vel = VectorRand()
    vel.z = math.Rand(0.7, 0.98)
    vel:Normalize()

    -- 复用单一持久 CLuaEmitter，避免每次受击新建/销毁发射器并强刷 GC
    if not sharedEmitter or not sharedEmitter:IsValid() then
        sharedEmitter = ParticleEmitter(pos)
    else
        sharedEmitter:SetPos(pos)
    end
    if not sharedEmitter or not sharedEmitter:IsValid() then return end

    local particle = sharedEmitter:Add("sprites/glow04_noz", pos)
    if not particle then return end

    local lifetime = GAMEMODE and GAMEMODE.DamageNumberLifetime or 1
    local dur = 2 * lifetime
    particle:SetDieTime(dur)
    particle:SetStartAlpha(0)
    particle:SetEndAlpha(0)
    particle:SetStartSize(0)
    particle:SetEndSize(0)
    particle:SetCollide(true)
    particle:SetBounce(0.7)
    particle:SetAirResistance(32)
    particle:SetGravity(gravity * (velscal ^ 2))
    particle:SetVelocity(math.Clamp(amount, 5, 50) * 4 * vel * velscal)

    particle.Amount = amount
    particle.DieTime = CurTime() + dur
    particle.Type = Type

    local n = #Particles
    if n >= MAX_DAMAGE_PARTICLES then
        table.remove(Particles, 1)
        n = n - 1
    end
    Particles[n + 1] = particle
end

function EFFECT:Think()
    return false
end

function EFFECT:Render()
end