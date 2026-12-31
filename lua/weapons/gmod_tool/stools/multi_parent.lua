TOOL.Category		= "Constraints"
TOOL.Name			= "#tool.multi_parent.name"
TOOL.Command		= nil
TOOL.ConfigName		= ""
TOOL.Information	= {
	{ name = "left" },
	{ name = "right_parent", stage = 0 },
	{ name = "right_unparent", stage = 1 },
	{ name = "reload_unparenting", stage = 0 },
	{ name = "reload_parenting", stage = 1 },
}

TOOL.ClientConVar[ "removeconstraints" ] = "0"
TOOL.ClientConVar[ "nocollide" ] = "0"
TOOL.ClientConVar[ "disablecollisions" ] = "0"
TOOL.ClientConVar[ "weld" ] = "0"
TOOL.ClientConVar[ "weight" ] = "0"
TOOL.ClientConVar[ "radius" ] = "256"
TOOL.ClientConVar[ "disableshadow" ] = "0"

-- Language strings copied here to avoid having to send the file to clients
-- TODO: Remove this section and only use localization files if this ever gets uploaded to the Workshop
if CLIENT then
	language.Add("tool.multi_parent.name", "Multi Parent/Unparent")
	language.Add("tool.multi_parent.desc", "Parent multiple props to one prop.")

	language.Add("tool.multi_parent.left", "Select a prop (Shift to select all, Use to area select)")
	language.Add("tool.multi_parent.right_parent", "Parent all selected entities to prop")
	language.Add("tool.multi_parent.right_unparent", "Unparent all selected entities")
	language.Add("tool.multi_parent.reload_unparenting", "Clear targets (Shift to switch to unparenting mode)")
	language.Add("tool.multi_parent.reload_parenting", "Clear targets (Shift to switch to parenting mode)")

	language.Add("tool.multi_parent.autoselectradius", "Auto Select Radius:")
	language.Add("tool.multi_parent.removeconstraints", "Remove Constraints")
	language.Add("tool.multi_parent.nocollide", "No Collide")
	language.Add("tool.multi_parent.weld", "Weld")
	language.Add("tool.multi_parent.disablecollisions", "Disable Collisions")
	language.Add("tool.multi_parent.weight", "Set Weight")
	language.Add("tool.multi_parent.disableshadow", "Disable Shadows")

	language.Add("tool.multi_parent.removeconstraints.help", "Remove all constraints before parenting. This cannot be undone!")
	language.Add("tool.multi_parent.nocollide.help", "Checking this creates a no collide constraint between the entity and parent. Unchecking will save on constraints (read: lag) but you will have to area-copy to duplicate your contraption.")
	language.Add("tool.multi_parent.weld.help", "Checking this creates a weld between the entity and parent. This will retain the physics on parented props and you will still be able to physgun them, but it will cause more lag (not recommended).")
	language.Add("tool.multi_parent.disablecollisions.help", "Disable all collisions before parenting. Useful for props that are purely for visual effect.")
	language.Add("tool.multi_parent.weight.help", "Checking this will set the entity's weight to 0.1 before parenting. Useful for props that are purely for visual effect.")
	language.Add("tool.multi_parent.disableshadow.help", "Disables shadows for parented entities.")

	language.Add("Undone_Multi-Parent", "Undone Multi Parent/Unparent")
	language.Add("tool.multi_parent.notify", "Multi Parent/Unparent: %s entities were selected.")
end

function TOOL.BuildCPanel( panel )
	panel:AddControl( "Slider", {
		Label = "#tool.multi_parent.autoselectradius",
		Type = "integer",
		Min = "64",
		Max = "1024",
		Command = "multi_parent_radius"
	} )
	panel:AddControl( "Checkbox", {
		Label = "#tool.multi_parent.removeconstraints",
		Command = "multi_parent_removeconstraints",
		Help = true
	} )
	panel:AddControl( "Checkbox", {
		Label = "#tool.multi_parent.nocollide",
		Command = "multi_parent_nocollide",
		Help = true
	} )
	panel:AddControl( "Checkbox", {
		Label = "#tool.multi_parent.weld",
		Command = "multi_parent_weld",
		Help = true
	} )
	panel:AddControl( "Checkbox", {
		Label = "#tool.multi_parent.disablecollisions",
		Command = "multi_parent_disablecollisions",
		Help = true
	} )
	panel:AddControl( "Checkbox", {
		Label = "#tool.multi_parent.weight",
		Command = "multi_parent_weight",
		Help = true
	} )
	panel:AddControl( "Checkbox", {
		Label = "#tool.multi_parent.disableshadow",
		Command = "multi_parent_disableshadow",
		Help = true
	} )
end

TOOL.entTbl = {}
TOOL.propMoveState = {}

function TOOL:Deploy()
	self.entTbl = {}
	self.propMoveState = {}
	return true
end

function TOOL:IsPropOwner( ply, ent )
	if CPPI then
		return ent:CPPIGetOwner() == ply
	else
		for k, v in pairs( g_SBoxObjects ) do
			for _, j in pairs( v ) do
				for _, e in pairs( j ) do
					if e == ent and k == ply:UniqueID() then return true end
				end
			end
		end
	end

	return false
end

function TOOL:IsSelected( ent )
	local eid = ent:EntIndex()

	return self.entTbl[eid] ~= nil
end

local defaultColor = Color( 0, 0, 0, 0 )
local parentColor = Color( 0, 255, 0, 100 )
local unparentColor = Color( 255, 0, 0, 100 )

function TOOL:Select( ent )
	local eid = ent:EntIndex()

	if not self:IsSelected( ent ) then -- Select
		local oldColor = ent:GetColor() or defaultColor
		local newColor = self:GetStage() == 0 and parentColor or unparentColor

		self.entTbl[eid] = oldColor
		ent:SetColor( newColor )
		ent:SetRenderMode( RENDERMODE_TRANSALPHA )
	end
end

function TOOL:Deselect( ent )
	local eid = ent:EntIndex()

	if self:IsSelected( ent ) then -- Deselect
		local col = self.entTbl[eid]
		ent:SetColor( col )
		self.entTbl[eid] = nil
	end
end

function TOOL:ParentCheck( child, parent )
	while IsValid( parent ) do
		if child == parent then
			return false
		end

		parent = parent:GetParent()
	end

	return true
end

local function sendNotification( selected, ply )
	net.Start( "MultiParent_SendNotification" )
		net.WriteUInt( selected, MAX_EDICT_BITS )
	net.Send( ply )
end

function TOOL:LeftClick( trace )
	local ent = trace.Entity

	if ent:IsValid() and ent:IsPlayer() then return end
	if SERVER and not util.IsValidPhysicsObject( ent, trace.PhysicsBone ) then return false end

	local ply = self:GetOwner()
	local inUse = ply:KeyDown( IN_USE )

	if not inUse and ent:IsWorld() then return false
