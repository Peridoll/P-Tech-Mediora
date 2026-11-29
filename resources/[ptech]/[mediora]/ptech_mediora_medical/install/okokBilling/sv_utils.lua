-- MEDIORA_EMS_SPLIT_V1
-- 導入先: okokBilling/sv_utils.lua。既存ファイルのバックアップ後に差し替え、okokBilling→Medicalを再起動。
-- 基準: Novill Resource/[okok]/okokBilling/sv_utils.lua（既存cats-advanced-name連携を保持）。
-- Medicalの印が付いたEMS請求だけ標準10%分配を除外し、組織への全額入金を維持する。
-- Medical側のconfig/ソースと同時に導入する。他の請求・個人医請求は従来の処理を使う。
local function medioraEmsInvoice(invoice)
    return type(invoice)=='table' and type(invoice.notes)=='string' and invoice.notes:sub(1,16)=='[MEDIORA_EMS_V1]'
end
local function medioraEmsCompatible()
    return Config.DatabaseTable=='okokbilling' and not Config.QBManagement and not Config.UseQBBanking
        and not Config.RenewedBanking and not Config.SocietyReceivesLessWithVAT and not Config.SocietyHasSocietyPrefix
end
exports('medioraEmsAdapter',function()return {version=1,fullSocietyDeposit=medioraEmsCompatible()}end)
-- /PayReference・通常支払い・自動引落の全てで、paidのDB反映後に確認する。
local function medioraEmsPaymentReceipt(ref)
    if type(ref)~='string' then return end
    MySQL.Async.fetchAll('SELECT * FROM '..Config.DatabaseTable..' WHERE ref_id=@ref AND status="paid"',{['@ref']=ref},function(rows)
        local invoice=rows and rows[1]
        if not medioraEmsInvoice(invoice) then return end
        MySQL.Async.execute([[UPDATE pmediora_ems_billing p JOIN okokbilling b ON b.id=p.invoice_id
            SET p.payment_confirmed=1,p.payment_at=b.paid_date WHERE b.ref_id=@ref AND b.status='paid'
             AND b.author_identifier=p.doctor_id AND b.receiver_identifier=p.patient_id
             AND b.invoice_value=p.amount AND b.society=p.society AND LEFT(b.notes,16)='[MEDIORA_EMS_V1]']],{['@ref']=ref},function(changed)
            if changed and changed>0 then TriggerEvent('ptech_mediora_medical:emsBill:paid',tonumber(invoice.id))end
        end)
    end)
end

QBCore = exports["qb-core"]:GetCoreObject()

Webhook = ''

QBCore.Functions.CreateCallback(Config.EventPrefix..":getPlayerGroup", function(source, cb)
    local isAdmin = false
	for k,v in ipairs(Config.AdminGroups) do
		if QBCore.Functions.HasPermission(source, v) then
			isAdmin = true
			break
		end
	end
	cb(isAdmin)
end)

QBCore.Functions.CreateCallback(Config.EventPrefix..":getPlayerInvoices", function(source, cb)
	local xPlayer = xPlayerSource(source)
	
	MySQLfetchAll('SELECT * FROM '..Config.DatabaseTable..' WHERE receiver_identifier = @identifier', {
		['@identifier'] = xPlayer.PlayerData.citizenid,
	}, function(result)
		cb(result)
	end)
end)

QBCore.Functions.CreateCallback(Config.EventPrefix .. ":getAllInvoices", function(source, cb)
	local xPlayer = xPlayerSource(source)
	local whereQuery = ''

	if Config.OnlyUnpaidCityInvoices then
		  whereQuery = ' WHERE status = "unpaid"'
	end

	MySQLfetchAll('SELECT * FROM ' .. Config.DatabaseTable .. whereQuery, {}, function(result)
		  cb(result)
	end)
end)

function xPlayerSource(source)
	return QBCore.Functions.GetPlayer(source)
end

function xPlayerCitizenID(citizenid)
	return QBCore.Functions.GetPlayerByCitizenId(citizenid)
end

function getMoneyAmount(xPlayer, account)
	local moneyCount = 0
	if account == "cash" then
		moneyCount = xPlayer.PlayerData.money.cash
	else
		moneyCount = xPlayer.PlayerData.money.bank
	end
	
	return moneyCount
end

function removeMoney(xPlayer, account, value)
	xPlayer.Functions.RemoveMoney(account, tonumber(value))
end

function addMoney(xPlayer, account, value)
	xPlayer.Functions.AddMoney(account, tonumber(value))
end

function playerAccountsQuery()
	return 'SELECT money FROM players WHERE citizenid'
end

function playerAccountSetQuery()
	return 'UPDATE players SET money'
end

function getPlayerAccount(user)
	return json.decode(user[1].money)
end

function getPlayerBankMoney(playerAccount)
	return playerAccount.bank
end

function setMinusAccount(playerAccount, value)
	playerAccount.bank = playerAccount.bank - value
	return playerAccount
end

function setPlusAccount(playerAccount, value)
	playerAccount.bank = playerAccount.bank + value
	return playerAccount
end

function getCoords(xPlayer)
	local source = xPlayer.PlayerData.source
	local ped = GetPlayerPed(source)
	return GetEntityCoords(ped)
end

function MySQLexecute(query, values, func)
    return MySQL.Async.execute(query, values, function(changed)
        if changed and changed>0 and query:find('SET status = "paid"',1,true) and values then
            medioraEmsPaymentReceipt(values['@ref_id'])
        end
        if func then func(changed)end
    end)
end

function MySQLfetchAll(query, values, func)
	return MySQL.Async.fetchAll(query, values, func)
end

function MySQLinsert(query, values, func)
	return MySQL.Async.insert(query, values, func)
end

-- ================================================================
-- cats-advanced-name 連携（NOVILL 追加）
-- cats-advanced-name で表示名を変えている人は、その名前を請求書に使う。
-- 変えていない人・cats-advanced-name が止まっている人はキャラ名のまま。
-- ================================================================
local CATS_RESOURCE = 'cats-advanced-name'
local CATS_CACHE_MS = 10000    -- 取得した表示名を使い回す時間
local CATS_TIMEOUT_MS = 4000   -- 返事を待つ最大時間
local catsNameCache = {}       -- [source] = { name = string|nil, time = number }

local function catsReady()
	return GetResourceState(CATS_RESOURCE) == 'started'
end

-- 複数人の表示名をまとめて取得してキャッシュに入れる（同時に問い合わせる）
local function fetchCatsNames(srcList)
	if not catsReady() then return end
	-- 待機できない場所（MySQLのコールバック内など）ではキャッシュだけ使う
	if not coroutine.isyieldable() then return end

	local now = GetGameTimer()
	local pending = {}
	for _, src in ipairs(srcList) do
		src = tonumber(src)
		if src then
			local cached = catsNameCache[src]
			if not (cached and now - cached.time < CATS_CACHE_MS) then
				local ok, reqId = pcall(function()
					return exports[CATS_RESOURCE]:RequestBillingName(src)
				end)
				if ok and reqId then
					pending[#pending + 1] = { src = src, id = reqId }
				end
			end
		end
	end

	local deadline = GetGameTimer() + CATS_TIMEOUT_MS
	while #pending > 0 and GetGameTimer() < deadline do
		Wait(50)
		for i = #pending, 1, -1 do
			local p = pending[i]
			local ok, res = pcall(function()
				return exports[CATS_RESOURCE]:GetBillingNameResult(p.id)
			end)
			if not ok or type(res) ~= 'table' then
				table.remove(pending, i)
			elseif res.done then
				catsNameCache[p.src] = { name = res.name, time = GetGameTimer() }
				table.remove(pending, i)
			end
		end
	end
end

AddEventHandler('playerDropped', function()
	catsNameCache[source] = nil
end)

local function normalizeName(str)
	str = tostring(str or '')
	str = str:gsub('\u{3000}', '')  -- 全角スペース
	str = str:gsub('%s', '')
	return str:lower()
end

function getName(identifier)
	local xPlayer = QBCore.Functions.GetPlayerByCitizenId(identifier)
	if not xPlayer then return nil end

	local charinfo = xPlayer.PlayerData.charinfo
	local charName = charinfo.firstname.." "..charinfo.lastname
	local src = xPlayer.PlayerData.source

	fetchCatsNames({ src })

	local cached = catsNameCache[src]
	local display = cached and cached.name
	if type(display) ~= 'string' then
		return charName
	end

	local n = normalizeName(display)
	-- 表示名がキャラ名と同じ（＝名前を変えていない）ならキャラ名のまま
	if n == '' or n == normalizeName(charName) or n == normalizeName(charinfo.lastname..charinfo.firstname) then
		return charName
	end

	return display
end

QBCore.Functions.CreateCallback(Config.EventPrefix..":getSocietyInvoices", function(source, cb, society)
	local xPlayer = xPlayerSource(source)
	society = xPlayer.PlayerData.job.label
	local whereQuery = ''

	if Config.OnlyUnpaidSocietyInvoices then
		whereQuery = ' AND status = "unpaid"'
	end

	MySQLfetchAll('SELECT * FROM '..Config.DatabaseTable..' WHERE lower(society_name) = @society'..whereQuery, {
		['@society'] = society:lower(),
	}, function(result)
		cb(result)
	end)
end)

RegisterServerEvent(Config.EventPrefix..":createInvoiceSociety")
AddEventHandler(Config.EventPrefix..":createInvoiceSociety", function(data)
	local authorPlayer = xPlayerSource(tonumber(data.authorPlayer.PlayerData.source))
	local receiverPlayer = xPlayerSource(tonumber(data.receiverPlayer.PlayerData.source))
	local item = data.item
	local price = data.price
	local note = data.note

	-- 表示名の取得はここ（待機できる場所）で先に済ませる
	fetchCatsNames({ authorPlayer.PlayerData.source, receiverPlayer.PlayerData.source })
	local author_name = tostring(getName(authorPlayer.PlayerData.citizenid))
	local receiver_name = tostring(getName(receiverPlayer.PlayerData.citizenid))

	local sqlFetchSociety = ""
	local sqlUpdateSociety = ""

	if(Config.QBManagement or Config.UseQBBanking) then
		if Config.UseQBBanking then
			sqlFetchSociety = "SELECT * FROM bank_accounts WHERE account_name"
		else
			sqlFetchSociety = "SELECT * FROM management_funds WHERE job_name"
		end
	elseif Config.RenewedBanking then
		sqlFetchSociety = "SELECT * FROM bank_accounts_new WHERE id"
	else
		sqlFetchSociety = "SELECT * FROM okokbanking_societies WHERE society"
	end
	MySQLfetchAll(sqlFetchSociety..' = @identifier', {
		['@identifier'] = Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(authorPlayer.PlayerData.job.name, "society_", "") or string.gsub(authorPlayer.PlayerData.job.name, "society_", ""),
	}, function(societyResult)
		if(societyResult) then
			local society_name = authorPlayer.PlayerData.job.label
			local society = ""
			if(Config.QBManagement or Config.UseQBBanking) then
				if Config.UseQBBanking then
					society = societyResult[1].account_name
				else
					society = societyResult[1].job_name
				end
			elseif Config.RenewedBanking then
				society = societyResult[1].id
			else
				society = Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(societyResult[1].society, "society_", "") or string.gsub(societyResult[1].society, "society_", "")
			end
			local author_id = tostring(authorPlayer.PlayerData.citizenid)
			local receiver_id = tostring(receiverPlayer.PlayerData.citizenid)
			MySQLinsert('INSERT INTO '..Config.DatabaseTable..' (ref_id, fees_amount, receiver_identifier, receiver_name, author_identifier, author_name, society, society_name, item, invoice_value, status, notes, sent_date, limit_pay_date) VALUES (CONCAT("'..Config.ReferencePrefix..'", UPPER(LEFT(UUID(), 8))), 0, @receiver_identifier, @receiver_name, @author_identifier, @author_name, @society, @society_name, @item, @invoice_value, @status, @notes, CURRENT_TIMESTAMP(), DATE_ADD(CURRENT_DATE, INTERVAL '..Config.DefaultLimitDate..' DAY))', {
				['@receiver_identifier'] = receiver_id,
				['@receiver_name'] = receiver_name,
				['@author_identifier'] = author_id,
				['@author_name'] = author_name,
				['@society'] = tostring(society),
				['@society_name'] = tostring(society_name),
				['@item'] = tostring(item),
				['@invoice_value'] = tostring(price),
				['@status'] = 'unpaid',
				['@notes'] = tostring(note)
			}, function (result)
				if result > 0 then
					TriggerClientEvent(Config.EventPrefix..":afterInvoice", authorPlayer.PlayerData.source, "Invoice Created Successfully!")
					TriggerClientEvent(Config.EventPrefix..':notification', receiverPlayer.PlayerData.source, _L('received_invoice').title, _L('received_invoice').text, _L('received_invoice').time, _L('received_invoice').type)
					if Webhook ~= "" then
						data = {
							playerid = authorPlayer.PlayerData.source,
							type = "create-invoice-job",
							author_id = ExtractIdentifiers(authorPlayer.PlayerData.source).license:gsub("license2:", ""),
							author_name = author_name,
							receiver_id = ExtractIdentifiers(receiverPlayer.PlayerData.source).license:gsub("license2:", ""),
							receiver_name = receiver_name,
							job = society_name,
							amount = tostring(price),
							item = tostring(item),
						}

						discordWebhook(data)
					end
				else
					TriggerClientEvent(Config.EventPrefix..":afterInvoice", authorPlayer.PlayerData.source, nil)
				end
			end)
		else
			cb("Player doesn't belong to any society")
		end
	end)
end)

RegisterServerEvent(Config.EventPrefix..":createInvoicePlayer")
AddEventHandler(Config.EventPrefix..":createInvoicePlayer", function(data)
	local authorPlayer = xPlayerSource(tonumber(data.authorPlayer.PlayerData.source))
	local receiverPlayer = xPlayerSource(tonumber(data.receiverPlayer.PlayerData.source))
	local item = data.item
	local price = data.price
	local note = data.note

	fetchCatsNames({ authorPlayer.PlayerData.source, receiverPlayer.PlayerData.source })
	local author_name = tostring(getName(authorPlayer.PlayerData.citizenid))
	local receiver_name = tostring(getName(receiverPlayer.PlayerData.citizenid))

	MySQLinsert('INSERT INTO '..Config.DatabaseTable..' (ref_id, fees_amount, receiver_identifier, receiver_name, author_identifier, author_name, society, society_name, item, invoice_value, status, notes, sent_date, limit_pay_date) VALUES (CONCAT("'..Config.ReferencePrefix..'", UPPER(LEFT(UUID(), 8))), 0, @receiver_identifier, @receiver_name, @author_identifier, @author_name, @society, @society_name, @item, @invoice_value, @status, @notes, CURRENT_TIMESTAMP(), DATE_ADD(CURRENT_DATE, INTERVAL '..Config.DefaultLimitDate..' DAY))', {
		['@receiver_identifier'] = tostring(receiverPlayer.PlayerData.citizenid),
		['@receiver_name'] = receiver_name,
		['@author_identifier'] = tostring(authorPlayer.PlayerData.citizenid),
		['@author_name'] = author_name,
		['@society'] = '',
		['@society_name'] = '',
		['@item'] = tostring(item),
		['@invoice_value'] = tostring(price),
		['@status'] = 'unpaid',
		['@notes'] = tostring(note)
	}, function (result)
		if result > 0 then
			TriggerClientEvent(Config.EventPrefix..":afterInvoice", authorPlayer.PlayerData.source, true)
			TriggerClientEvent(Config.EventPrefix..':notification', receiverPlayer.PlayerData.source, _L('received_invoice').title, _L('received_invoice').text, _L('received_invoice').time, _L('received_invoice').type)
			if Webhook ~= "" then
				data = {
					playerid = authorPlayer.PlayerData.source,
					type = "create-invoice-player",
					author_id = ExtractIdentifiers(authorPlayer.PlayerData.source).license:gsub("license2:", ""),
					author_name = author_name,
					receiver_id = ExtractIdentifiers(receiverPlayer.PlayerData.source).license:gsub("license2:", ""),
					receiver_name = receiver_name,
					amount = tostring(price),
					item = tostring(item),
				}

				discordWebhook(data)
			end
		else
			TriggerClientEvent(Config.EventPrefix..":afterInvoice", authorPlayer.PlayerData.source, nil)
		end
	end)
end)

function playerPayInvoice(invoice, cb)

	local receiver_identifier = invoice.receiver_identifier
	local author_identifier = invoice.author_identifier
	local ref_id = invoice.ref_id

	xReceiver = QBCore.Functions.GetPlayerByCitizenId(receiver_identifier)
	xAuthor = QBCore.Functions.GetPlayerByCitizenId(author_identifier)

	if(xReceiver == nil) then
		MySQLfetchAll(playerAccountsQuery()..' = @id', {
			['@id'] = receiver_identifier
		}, function(account)
			if account ~= nil and json.encode(account) ~= '[]' then
				local playerAccount = getPlayerAccount(account)
				if tonumber(playerAccount.bank) >= (invoice.invoice_value) or Config.AllowMoneyToGoNegative then
					playerAccount = json.encode(setMinusAccount(playerAccount, invoice.invoice_value))
			
					MySQLexecute(playerAccountSetQuery()..' = @playerAccount WHERE citizenid = @target', {
						['@playerAccount'] = playerAccount,
						['@target'] = receiver_identifier
					}, function(changed)
						if xAuthor == nil then
							MySQLfetchAll(playerAccountsQuery()..' = @id', {
								['@id'] = author_identifier
							}, function(account)
								if account ~= nil and json.encode(account) ~= '[]' then
									local playerAccount = getPlayerAccount(account)
									playerAccount = json.encode(setPlusAccount(playerAccount, invoice.invoice_value))
							
									MySQLexecute(playerAccountSetQuery()..' = @playerAccount WHERE citizenid = @target', {
										['@playerAccount'] = playerAccount,
										['@target'] = author_identifier
									}, function(changed)	
										MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
											['@ref_id'] = ref_id
										}, function(changed)
											if Config.UseOKOKBankingTransactions then
												TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
											end
											if(cb ~= nil) then
												if Webhook ~= "" then
													data = {
														playerid = receiver_identifier,
														type = "paid-invoice",
														ref_id = ref_id,
														amount = invoice.invoice_value,
													}

													discordWebhook(data)
												end
												cb("paid with success")
											end
										end)
									end)
								else
									MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
										['@ref_id'] = ref_id
									}, function(changed)
											if Config.UseOKOKBankingTransactions then
												TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
											end
										if(cb ~= nil) then
											if Webhook ~= "" then
												data = {
													playerid = receiver_identifier,
													type = "paid-invoice",
													ref_id = ref_id,
													amount = invoice.invoice_value,
												}

												discordWebhook(data)
											end
											cb("paid with success")
										end
									end)
								end
							end)
						else
							addMoney(xAuthor, "bank", invoice.invoice_value)
							MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
								['@ref_id'] = ref_id
							}, function(changed)
								if Config.AuthorReceiveNotification then
									TriggerClientEvent(Config.EventPrefix..':notification', xAuthor.PlayerData.source, "Invoice", "A new invoice was paid", 5000, "success")
								end
								if Config.UseOKOKBankingTransactions then
									TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
								end
								if(cb ~= nil) then
									if Webhook ~= "" then
										data = {
											playerid = xReceiver.PlayerData.source,
											type = "paid-invoice",
											ref_id = ref_id,
											amount = invoice.invoice_value,
										}

										discordWebhook(data)
									end
									cb("paid with success")
								end
							end)
						end						
					end)
				end
			else
				if xAuthor == nil then
					MySQLfetchAll(playerAccountsQuery()..' = @id', {
						['@id'] = author_identifier
					}, function(account)
						if account ~= nil and json.encode(account) ~= '[]' then
							local playerAccount = getPlayerAccount(account)
							playerAccount = json.encode(setPlusAccount(playerAccount, invoice.invoice_value))
					
							MySQLexecute(playerAccountSetQuery()..' = @playerAccount WHERE citizenid = @target', {
								['@playerAccount'] = playerAccount,
								['@target'] = author_identifier
							}, function(changed)	
								MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
									['@ref_id'] = ref_id
								}, function(changed)
									if Config.UseOKOKBankingTransactions then
										TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
									end
									if(cb ~= nil) then
										if Webhook ~= "" then
											data = {
												playerid = receiver_identifier,
												type = "paid-invoice",
												ref_id = ref_id,
												amount = invoice.invoice_value,
											}

											discordWebhook(data)
										end
										cb("paid with success")
									end
								end)
							end)
						else
							MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
								['@ref_id'] = ref_id
							}, function(changed)
								if Config.UseOKOKBankingTransactions then
									TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
								end
								if(cb ~= nil) then
									if Webhook ~= "" then
										data = {
											playerid = receiver_identifier,
											type = "paid-invoice",
											ref_id = ref_id,
											amount = invoice.invoice_value,
										}

										discordWebhook(data)
									end
									cb("paid with success")
								end
							end)
						end
					end)
				else
					addMoney(xAuthor, "bank", invoice.invoice_value)
					MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
						['@ref_id'] = ref_id
					}, function(changed)
						if Config.AuthorReceiveNotification then
							TriggerClientEvent(Config.EventPrefix..':notification', xAuthor.PlayerData.source, "Invoice", "A new invoice was paid", 5000, "success")
						end
						if Config.UseOKOKBankingTransactions then
							TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
						end
						if(cb ~= nil) then
							if Webhook ~= "" then
								data = {
									playerid = xReceiver.PlayerData.source,
									type = "paid-invoice",
									ref_id = ref_id,
									amount = invoice.invoice_value,
								}

								discordWebhook(data)
							end
							cb("paid with success")
						end
					end)
				end	
			end
		end)
	else
		if tonumber(getMoneyAmount(xReceiver, "bank")) >= (invoice.invoice_value) or Config.AllowMoneyToGoNegative then
			removeMoney(xReceiver, "bank", invoice.invoice_value)
			if xAuthor == nil then
				if invoice.author_identifier == 'custom' then
					MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
						['@ref_id'] = ref_id
					}, function(changed)
						if Config.UseOKOKBankingTransactions then
							TriggerEvent('okokBanking:AddNewTransaction', invoice.receiver_name, invoice.receiver_identifier, invoice.author_name, invoice.author_identifier, invoice.invoice_value, invoice.item)
						end
						if(cb ~= nil) then
							if Webhook ~= "" then
								data = {
									playerid = xReceiver.PlayerData.source,
									type = "paid-invoice",
									ref_id = ref_id,
									amount = invoice.invoice_value,
								}

								discordWebhook(data)
							end
							cb("paid with success")
						end
					end)
				else
					MySQLfetchAll(playerAccountsQuery()..' = @id', {
						['@id'] = author_identifier
					}, function(account)
						if account ~= nil and json.encode(account) ~= '[]' then
							local playerAccount = getPlayerAccount(account)
							playerAccount = json.encode(setPlusAccount(playerAccount, invoice.invoice_value))
					
							MySQLexecute(playerAccountSetQuery()..' = @playerAccount WHERE citizenid = @target', {
								['@playerAccount'] = playerAccount,
								['@target'] = author_identifier
							}, function(changed)	
								MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
									['@ref_id'] = ref_id
								}, function(changed)
									if Config.UseOKOKBankingTransactions then
										TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
									end
									if(cb ~= nil) then
										if Webhook ~= "" then
											data = {
												playerid = xReceiver.PlayerData.source,
												type = "paid-invoice",
												ref_id = ref_id,
												amount = invoice.invoice_value,
											}

											discordWebhook(data)
										end
										cb("paid with success")
									end
								end)
							end)
						else
							MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
								['@ref_id'] = ref_id
							}, function(changed)
								if Config.UseOKOKBankingTransactions then
									TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
								end
								if(cb ~= nil) then
									if Webhook ~= "" then
										data = {
											playerid = xReceiver.PlayerData.source,
											type = "paid-invoice",
											ref_id = ref_id,
											amount = invoice.invoice_value,
										}

										discordWebhook(data)
									end
									cb("paid with success")
								end
							end)
						end
					end)
				end
			else
				addMoney(xAuthor, "bank", invoice.invoice_value)
				MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
					['@ref_id'] = ref_id
				}, function(changed)
					if Config.AuthorReceiveNotification then
						TriggerClientEvent(Config.EventPrefix..':notification', xAuthor.PlayerData.source, "Invoice", "A new invoice was paid", 5000, "success")
					end
					if Config.UseOKOKBankingTransactions then
						TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
					end
					if(cb ~= nil) then
						if Webhook ~= "" then
							data = {
								playerid = xReceiver.PlayerData.source,
								type = "paid-invoice",
								ref_id = ref_id,
								amount = invoice.invoice_value,
							}

							discordWebhook(data)
						end
						cb("paid with success")
					end
				end)
			end	
		else
			TriggerClientEvent(Config.EventPrefix..':notification', xReceiver.PlayerData.source, _L('paid_error').title, _L('paid_error').text, _L('paid_error').time, _L('paid_error').type)
		end
	end
end

function authorInvoiceReceive(invoice)
    if medioraEmsInvoice(invoice) then return end
	if Config.AuthorReceivesAPercentage then
		local xAuthor = QBCore.Functions.GetPlayerByCitizenId(tostring(invoice.author_identifier))
		local receive = tonumber(invoice.invoice_value)
		authorReceive = receive * (Config.AuthorPercentage / 100)
		receive = receive - authorReceive


		if xAuthor == nil then
			MySQLfetchAll(playerAccountsQuery()..' = @id', {
				['@id'] = invoice.author_identifier
			}, function(account)
				if account ~= nil and json.encode(account) ~= '[]' then
					local playerAccount = getPlayerAccount(account)
					playerAccount = json.encode(setPlusAccount(playerAccount, receive))
			
					MySQLexecute(playerAccountSetQuery()..' = @playerAccount WHERE citizenid = @target', {
						['@playerAccount'] = playerAccount,
						['@target'] = invoice.author_identifier
					}, function(changed)	
						MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
							['@ref_id'] = invoice.ref_id
						}, function(changed)
							if Config.UseOKOKBankingTransactions then
								TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
							end
							if(cb ~= nil) then
								cb("paid with success")

							end
						end)
					end)
				else
					MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
						['@ref_id'] = invoice.ref_id
					}, function(changed)
						if Config.UseOKOKBankingTransactions then
							TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
						end
						if(cb ~= nil) then
							cb("paid with success")
						end
					end)
				end
			end)
		else
			addMoney(xAuthor, "bank", authorReceive)
			MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
				['@ref_id'] = invoice.ref_id
			}, function(changed)
				if(cb ~= nil) then
					cb("paid with success")

				end
			end)
		end	
	end
end

function societyPayInvoice(invoice, cb)
    if medioraEmsInvoice(invoice) and not medioraEmsCompatible() then
        if cb then cb('EMS billing adapter configuration is incompatible')end
        return
    end
	local ref_id = invoice.ref_id

	local sqlFetchSociety = ""
	local sqlUpdateSociety = ""

	if(Config.QBManagement or Config.UseQBBanking) then
		if Config.UseQBBanking then
			sqlFetchSociety = "SELECT * FROM bank_accounts WHERE account_name"
			sqlUpdateSociety = "UPDATE bank_accounts SET account_balance = @value WHERE account_name = @target"
		else
			sqlFetchSociety = "SELECT * FROM management_funds WHERE job_name"
			sqlUpdateSociety = "UPDATE management_funds SET amount = @value WHERE job_name = @target"
		end
	elseif Config.RenewedBanking then
		sqlFetchSociety = "SELECT * FROM bank_accounts_new WHERE id"
		sqlUpdateSociety = "UPDATE bank_accounts_new SET amount = @value WHERE id = @target"
	else
		sqlFetchSociety = "SELECT * FROM okokbanking_societies WHERE society"
		sqlUpdateSociety = "UPDATE okokbanking_societies SET value = @value WHERE society = @target"
	end
	
	MySQLfetchAll(sqlFetchSociety..' = @identifier', {
		['@identifier'] = Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""),
	}, function(society_bank)
		local society_bank = society_bank[1]
		local xReceiver = QBCore.Functions.GetPlayerByCitizenId(invoice.receiver_identifier)
		local invoice_value = (Config.AuthorReceivesAPercentage and not medioraEmsInvoice(invoice)) and tonumber(invoice.invoice_value) - (tonumber(invoice.invoice_value) * (Config.AuthorPercentage / 100)) or tonumber(invoice.invoice_value)

		if society_bank == nil then
			local checkTable = "management_funds"
			if not Config.QBManagement then
				checkTable = "okokbanking_societies"
			elseif Config.UseQBBanking then
				checkTable = "bank_accounts" 
			elseif Config.RenewedBanking then
				checkTable = "bank_accounts_new"
			end
			print("\27[31mSociety \27[33m"..invoice.society.."\27[31m doesn't exist"..string.char(10)..string.char(13).."\27[31mInvoice id: \27[33m"..invoice.id.."\27[31m"..string.char(10)..string.char(13).."\27[31mMake sure the society is in the \27[33m"..checkTable.." \27[31mtable")
			return
		end

		if xReceiver == nil then
			MySQLfetchAll(playerAccountsQuery()..' = @id', {
				['@id'] = invoice.receiver_identifier
			}, function(account)
				if account ~= nil and json.encode(account) ~= '[]' then
					local receiverAccount = getPlayerAccount(account)
					local bank = nil
					if receiverAccount.bank < tonumber(invoice.invoice_value) and not Config.AllowMoneyToGoNegative then return end
					if Config.SocietyReceivesLessWithVAT == true then
						local value = tonumber(invoice.invoice_value)
						value = value - (value * (Config.VATPercentage/100))
						bank = getPlayerBankMoney(receiverAccount)
						receiverAccount = json.encode(setMinusAccount(receiverAccount, value))
					else
						bank = getPlayerBankMoney(receiverAccount)
						receiverAccount = json.encode(setMinusAccount(receiverAccount, tonumber(invoice.invoice_value)))
					end

					

					if(bank >= 0 or Config.AllowMoneyToGoNegative) then
						local societyMoney = Config.QBManagement and society_bank.amount or society_bank.value
						if Config.UseQBBanking then
							societyMoney = society_bank.account_balance
						end
						if Config.QBManagement or Config.UseQBBanking then
							if Config.UseQBBanking then
								exports['qb-banking']:AddMoney(Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""), invoice_value)
							else
								exports['qb-management']:AddMoney(Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""), invoice_value)
							end
						elseif Config.RenewedBanking then
							exports['Renewed-Banking']:addAccountMoney(Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""), invoice_value)
						else
							exports['okokBanking']:AddMoney(Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""), invoice_value)
						end
						
						MySQLexecute(playerAccountSetQuery()..' = @playerAccount WHERE citizenid = @target', {
							['@playerAccount'] = receiverAccount,
							['@target'] = invoice.receiver_identifier
						}, function(changed)
							MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
								['@ref_id'] = ref_id
							}, function(changed)
								if Config.AuthorReceiveNotification then
									local xAuthor = QBCore.Functions.GetPlayerByCitizenId(invoice.author_identifier)
									if xAuthor ~= nil then
										TriggerClientEvent(Config.EventPrefix..':notification', xAuthor.PlayerData.source, "Invoice", "A new invoice was paid", 5000, "success")
									end
								end
								if(cb ~= nil) then
									authorInvoiceReceive(invoice)
									if Webhook ~= "" then
										data = {
											playerid = xReceiver.PlayerData.source,
											type = "paid-invoice",
											ref_id = ref_id,
											amount = tonumber(invoice.invoice_value),
										}

										discordWebhook(data)
									end
									cb("paid with success")
								end
							end)
						end)	
					end
				end
			end)
		else
			if getMoneyAmount(xReceiver, "bank") >= tonumber(invoice.invoice_value) or Config.AllowMoneyToGoNegative then
				removeMoney(xReceiver, "bank", tonumber(invoice.invoice_value))
				local value = 0
				local societyMoney
				if(Config.QBManagement or Config.UseQBBanking) then
					if Config.UseQBBanking then
						societyMoney = society_bank.account_balance
					else
						societyMoney = society_bank.amount
					end
				elseif Config.RenewedBanking then
					societyMoney = society_bank.amount
				else
					societyMoney = society_bank.value
				end

				if Config.SocietyReceivesLessWithVAT == false then
					value = invoice_value
				else
					value = invoice_value
					value = value - (value * (Config.VATPercentage/100))					
				end
				if Config.QBManagement or Config.UseQBBanking then
					if Config.UseQBBanking then 
						exports['qb-banking']:AddMoney(Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""), value)
					else
						exports['qb-management']:AddMoney(Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""), value)
					end
				elseif Config.RenewedBanking then 
					exports['Renewed-Banking']:addAccountMoney(Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""), value)
				else
					exports['okokBanking']:AddMoney(Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""), value)
				end

				MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
					['@ref_id'] = ref_id
				}, function(changed)
					if Config.AuthorReceiveNotification then
						local xAuthor = QBCore.Functions.GetPlayerByCitizenId(invoice.author_identifier)
						if xAuthor ~= nil then
							TriggerClientEvent(Config.EventPrefix..':notification', xAuthor.PlayerData.source, "Invoice", "A new invoice was paid", 5000, "success")
						end
					end
					if Config.UseOKOKBankingTransactions then
						TriggerEvent('okokBanking:AddNewTransaction', invoice.society, invoice.society, invoice.receiver_name, invoice.receiver_identifier, invoice.invoice_value, invoice.item)
					end
					if(cb ~= nil) then
						authorInvoiceReceive(invoice)
						if Webhook ~= "" then
							data = {
								playerid = xReceiver.PlayerData.source,
								type = "paid-invoice",
								ref_id = ref_id,
								amount = tonumber(invoice.invoice_value),
							}

							discordWebhook(data)
						end
						cb("paid with success")
					end
				end)
			else
				TriggerClientEvent(Config.EventPrefix..':notification', xReceiver.PlayerData.source, _L('paid_error').title, _L('paid_error').text, _L('paid_error').time, _L('paid_error').type)
			end
		end
	end)
end

QBCore.Functions.CreateCallback(Config.EventPrefix..":PayReference", function(source, cb, ref_id)
	MySQLfetchAll('SELECT * FROM '..Config.DatabaseTable..' WHERE ref_id = @identifier', {
		['@identifier'] = ref_id,
	}, function(invoice)
		local xPlayer = QBCore.Functions.GetPlayer(source)
		local invoice = invoice[1]
        if medioraEmsInvoice(invoice) and not medioraEmsCompatible() then cb('EMS billing adapter configuration is incompatible');return end

		
		if(invoice["society"] == "") then
			local author_identifier = invoice.author_identifier
			xAuthor = QBCore.Functions.GetPlayerByCitizenId(author_identifier)
			if tonumber(getMoneyAmount(xPlayer, "bank")) >= (invoice.invoice_value) or Config.AllowMoneyToGoNegative then
				removeMoney(xPlayer, "bank", invoice.invoice_value)
				if xAuthor == nil then
					if invoice.author_identifier == 'custom' then
						MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
							['@ref_id'] = ref_id
						}, function(changed)
							if Config.UseOKOKBankingTransactions then
								TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
							end
							if(cb ~= nil) then
								cb("paid with success")
							end
						end)
					else
						MySQLfetchAll(playerAccountsQuery()..' = @id', {
							['@id'] = author_identifier
						}, function(account)
							if account ~= nil and json.encode(account) ~= '[]' then
								local playerAccount = getPlayerAccount(account)
								playerAccount = json.encode(setPlusAccount(playerAccount, invoice.invoice_value))
						
								MySQLexecute(playerAccountSetQuery()..' = @playerAccount WHERE citizenid = @target', {
									['@playerAccount'] = playerAccount,
									['@target'] = author_identifier
								}, function(changed)	
									MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
										['@ref_id'] = ref_id
									}, function(changed)
										if Config.UseOKOKBankingTransactions then
											TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
										end
										cb("paid with success")
									end)
								end)
							else
								MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
									['@ref_id'] = ref_id
								}, function(changed)
									if Config.UseOKOKBankingTransactions then
										TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
									end
									cb("paid with success")
								end)
							end
						end)
					end
				else
					addMoney(xAuthor, "bank", invoice.invoice_value)
					MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
						['@ref_id'] = ref_id
					}, function(changed)
						if Config.AuthorReceiveNotification then
							TriggerClientEvent(Config.EventPrefix..':notification', xAuthor.PlayerData.source, "Invoice", "A new invoice was paid", 5000, "success")
						end
						if Config.UseOKOKBankingTransactions then
							TriggerEvent('okokBanking:AddNewTransaction', invoice.author_name, invoice.author_identifier, invoice.receiver_name, invoice.receiver_identifier,  invoice.invoice_value, invoice.item)
						end
						cb("paid with success")
					end)
				end	
			else
				TriggerClientEvent(Config.EventPrefix..':notification', xPlayer.PlayerData.source, _L('paid_error').title, _L('paid_error').text, _L('paid_error').time, _L('paid_error').type)
			end	
		else
			local sqlFetchSociety = ""
			local sqlUpdateSociety = ""

			if(Config.QBManagement or Config.UseQBBanking) then
				if Config.UseQBBanking then
					sqlFetchSociety = "SELECT * FROM bank_accounts WHERE account_name"
					sqlUpdateSociety = "UPDATE bank_accounts SET account_balance = @value WHERE account_name = @target"
				else
					sqlFetchSociety = "SELECT * FROM management_funds WHERE job_name"
					sqlUpdateSociety = "UPDATE management_funds SET amount = @value WHERE job_name = @target"
				end
			elseif Config.RenewedBanking then
				sqlFetchSociety = "SELECT * FROM bank_accounts_new WHERE id"
				sqlUpdateSociety = "UPDATE bank_accounts_new SET amount = @value WHERE id = @target"
			else
				sqlFetchSociety = "SELECT * FROM okokbanking_societies WHERE society"
				sqlUpdateSociety = medioraEmsInvoice(invoice) and "UPDATE okokbanking_societies SET value = value + @value WHERE society = @target" or "UPDATE okokbanking_societies SET value = @value WHERE society = @target"
			end

			MySQLfetchAll(sqlFetchSociety..' = @identifier', {
				['@identifier'] = Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", ""),
			}, function(society_bank)
				local society_bank = society_bank[1]
		
				if getMoneyAmount(xPlayer, "bank") >= (invoice.invoice_value) or Config.AllowMoneyToGoNegative then
					removeMoney(xPlayer, "bank", invoice.invoice_value)
					local value = 0
					local societyMoney = Config.QBManagement and society_bank.amount or society_bank.value
					if Config.UseQBBanking then
						societyMoney = society_bank.account_balance
					elseif Config.RenewedBanking then
						societyMoney = society_bank.amount
					end

					if Config.SocietyReceivesLessWithVAT == false then
						value = (medioraEmsInvoice(invoice) and 0 or societyMoney) + (invoice.invoice_value)
					else
						value = (invoice.invoice_value)
						value = value - (value * (Config.VATPercentage/100))
						value = value + societyMoney
					end
					MySQLexecute(sqlUpdateSociety, {
						['@value'] = value,
						['@target'] = Config.SocietyHasSocietyPrefix and 'society_'..string.gsub(invoice.society, "society_", "") or string.gsub(invoice.society, "society_", "")
					}, function(changed)
						if Config.UseOKOKBankingTransactions then
							TriggerEvent('okokBanking:AddNewTransaction', invoice.society, invoice.society, invoice.receiver_name, invoice.receiver_identifier, invoice.invoice_value, invoice.item)
						end
						MySQLexecute('UPDATE '..Config.DatabaseTable..' SET status = "paid", paid_date = CURRENT_TIMESTAMP() WHERE ref_id = @ref_id', {
							['@ref_id'] = ref_id
						}, function(changed)
							if Config.AuthorReceiveNotification then
								local xAuthor = QBCore.Functions.GetPlayerByCitizenId(invoice.author_identifier)
								if xAuthor ~= nil then
									TriggerClientEvent(Config.EventPrefix..':notification', xAuthor.PlayerData.source, "Invoice", "A new invoice was paid", 5000, "success")
								end
							end
							cb("paid with success")
						end)
					end)
				else
					TriggerClientEvent(Config.EventPrefix..':notification', xPlayer.PlayerData.source, _L('paid_error').title, _L('paid_error').text, _L('paid_error').time, _L('paid_error').type)
				end
			end)
		end	
	end)
end)

RegisterServerEvent(Config.EventPrefix..":PayInvoice")
AddEventHandler(Config.EventPrefix..":PayInvoice", function(invoiceID)
    MySQLfetchAll('SELECT * FROM '..Config.DatabaseTable..' WHERE id = @id', {
        ['@id'] = invoiceID,
    }, function(invoice)
        local xReceiver = xPlayerCitizenID(invoice[1]["receiver_identifier"])
        if(invoice[1]["society"] == "" or invoice[1]["society"] == nil or string.gsub(invoice[1]["society"], "%s+", "") == "") then
            playerPayInvoice(invoice[1], cb)
        else
            societyPayInvoice(invoice[1], cb)
        end    
    end)
end)

QBCore.Functions.CreateCallback(Config.EventPrefix..":Get10NearestPlayers", function(source, cb)
	local xPlayer = xPlayerSource(source)
	local sourceCoords = nil
	local playersList = getNearPlayers(source)
	local playersNamesCoordsList = {}

	if(#playersList > 0) then
		-- 近くの人の表示名をまとめて先に取得（一人ずつ待たないように）
		local catsTargets = {}
		for _, player in ipairs(playersList) do
			if player.serverId ~= source then
				catsTargets[#catsTargets + 1] = player.serverId
			end
		end
		fetchCatsNames(catsTargets)

		--get coordinates from player that is not source
		for index, player in ipairs(playersList) do
			if sourceCoords == nil then
				sourceCoords = player.myCoords
			end
			if(player.serverId ~= source) then
				local ped = GetPlayerPed(player.serverId)
				if IsEntityVisible(ped) then
					local xTarget = xPlayerSource(player.serverId)
					local playerNamesCoords = {}
					local name = getName(xTarget.PlayerData.citizenid)
					playerNamesCoords = {
						xTarget.PlayerData.source,
						name,
						player.coords
					}
					table.insert(playersNamesCoordsList, playerNamesCoords)
				end
			end
		end
		
		--transform coordinates in distance
		local playerNamesDistanceList = {}
		for index, player in ipairs(playersNamesCoordsList) do
			local dist = #(sourceCoords - player[3])
			if dist <= Config.InvoiceDistance then
				local playerNamesDistance = {}
				playerNamesDistance["id"] = player[1]
				playerNamesDistance["name"] = player[2]
				playerNamesDistance["distance"] = dist
				table.insert(playerNamesDistanceList, playerNamesDistance)
			end
		end

		table.sort(playerNamesDistanceList, compare)
	
		local tenNearestPlayers = {}
		local i = 1
		for index, value in ipairs(playerNamesDistanceList) do
			if i < 10 then
				tenNearestPlayers[index] = value
			end
			i = i + 1
		end
	
		cb(tenNearestPlayers)
	else
		cb(nil)
	end
	
end)

function checkTimeLeft()
	MySQLfetchAll('SELECT *, TIMESTAMPDIFF(HOUR, limit_pay_date, CURRENT_TIMESTAMP()) AS "timeLeft" FROM '..Config.DatabaseTable..' WHERE status = @status', {
		['@status'] = 'unpaid'
	}, function(result)
	if result ~= nil then
			if result[1] ~= nil then
				for k, v in ipairs(result) do
					if v.timeLeft < 0 and Config.FeeAfterEachDay then
						local invoice_value = v.invoice_value * (Config.FeeAfterEachDayPercentage / 100 + 1)
						MySQLexecute('UPDATE '..Config.DatabaseTable..' SET fees_amount = @fees_amount WHERE id = @id', {
							['@fees_amount'] = v.invoice_value * (Config.FeeAfterEachDayPercentage / 100),
							['@id'] = v.id
						})
					elseif v.timeLeft >= 0 and Config.UseAutoPay then
						if v.society == nil or v.society == "" or string.gsub(v.society, "%s+", "") == "" then
							playerPayInvoice(v)
						else					
							societyPayInvoice(v)
						end
					end
				end
			end
		end
	end)
	Citizen.Wait(500)
	SetTimeout(Config.CheckForUnpaidInvoicesEvery * 60000, checkTimeLeft)
end

if Config.UseAutoPay then
	Citizen.CreateThread(function() 
		checkTimeLeft()
	end)
end

-------------------------- IDENTIFIERS

function ExtractIdentifiers(id)
	local identifiers = {
		steam = "",
		ip = "",
		discord = "",
		license = "",
		xbl = "",
		live = ""
	}

	for i = 0, GetNumPlayerIdentifiers(id) - 1 do
		local playerID = GetPlayerIdentifier(id, i)

		if string.find(playerID, "steam") then
			identifiers.steam = playerID
		elseif string.find(playerID, "ip") then
			identifiers.ip = playerID
		elseif string.find(playerID, "discord") then
			identifiers.discord = playerID
		elseif string.find(playerID, "license") then
			identifiers.license = playerID
		elseif string.find(playerID, "xbl") then
			identifiers.xbl = playerID
		elseif string.find(playerID, "live") then
			identifiers.live = playerID
		end
	end

	return identifiers
end

-------------------------- WEBHOOK

function discordWebhook(data)
	local color = '65352'
	local category = 'default'
	local identifierlist = ExtractIdentifiers(data.playerid)
	local identifier = identifierlist.license:gsub("license2:", "")
	local discord = "<@"..identifierlist.discord:gsub("discord:", "")..">"
	local description = ''

	if data.type == 'paid-invoice' then
		color = Config.PayInvoiceWebhookColor
		category = 'paid an invoice'
		local ref_id = data.ref_id
		local amount = data.amount
		description = '**Action:** '..category..'\n\n**Reference:** '..ref_id..'\n**Value:** '..amount
	
	elseif data.type == 'create-invoice-job' then
		color = Config.CreateJobInvoiceWebhookColor
		category = 'Sent an invoice as '..data.job
		local author_id = data.author_id
		local author_name = data.author_name
		local receiver_id = data.receiver_id
		local receiver_name = data.receiver_name
		local job = data.job
		local item = data.item
		local amount = data.amount
		description = '**Action:** '..category..'\n\n**Job:** '..job..'\n**Item:** '..item..'\n**Value:** '..amount..'\n\n**Author:** '..author_name..'\n**Author Identifier:** '..author_id..'\n**Receiver:** '..receiver_name..'\n**Receiver Identifier:** '..receiver_id
	
	elseif data.type == 'create-invoice-player' then
		color = Config.CreatePersonalInvoiceWebhookColor
		category = 'Sent a personal invoice'
		local author_id = data.author_id
		local author_name = data.author_name
		local receiver_id = data.receiver_id
		local receiver_name = data.receiver_name
		local item = data.item
		local amount = data.amount
		description = '**Action:** '..category..'\n\n**Item:** '..item..'\n**Value:** '..amount..'\n\n**Author:** '..author_name..'\n**Author Identifier:** '..author_id..'\n**Receiver:** '..receiver_name..'\n**Receiver Identifier:** '..receiver_id

	elseif data.type == 'cancel-invoice' then
		color = Config.CancelInvoiceWebhookColor
		category = 'Invoice was canceled'
		local ref_id = data.ref_id
		local player_id = data.player_id
		local player_name = data.player_name
		description = '**Action:** '..category..'\n\n**Reference:** '..ref_id..'\n\n**Canceled by:** '..player_name..'\n**Identifier:** '..player_id
		
	elseif data.type == 'create-invoice-custom' then
		color = Config.CreateJobInvoiceWebhookColor
		category = 'Sent a custom invoice'
		local author_id = data.author_id
		local author_name = data.author_name
		local receiver_id = data.receiver_id
		local receiver_name = data.receiver_name
		local item = data.item
		local amount = data.amount
		description = '**Action:** '..category..'\n\n**Item:** '..item..'\n**Value:** '..amount..'\n\n**Author:** '..author_name..'\n**Author Identifier:** '..author_id..'\n**Receiver:** '..receiver_name..'\n**Receiver Identifier:** '..receiver_id

	end

	local information = {
		{
			["color"] = color,
			["author"] = {
				["icon_url"] = Config.IconURL,
				["name"] = Config.ServerName..' - Logs',
			},
			["title"] = 'BILLING',
			["description"] = description..'\n\n**ID:** '..data.playerid..'\n**Identifier:** '..identifier..'\n**Discord:** '..discord,
			["footer"] = {
				["text"] = os.date(Config.DateFormat),
			}
		}
	}

	PerformHttpRequest(Webhook, function(err, text, headers) end, 'POST', json.encode({username = Config.BotName, embeds = information}), {['Content-Type'] = 'application/json'})
end