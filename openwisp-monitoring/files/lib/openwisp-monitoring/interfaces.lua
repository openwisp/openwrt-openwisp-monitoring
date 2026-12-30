-- retrieve interfaces information
local utils = require('openwisp-monitoring.utils')

local nixio = require('nixio')
local nixio_data = nixio.getifaddrs()

local uci = require('uci')
local uci_cursor = uci.cursor()

local ubus_lib = require('ubus')
local ubus = ubus_lib.connect()
if not ubus then error('Failed to connect to ubusd') end
local interface_data = ubus:call('network.interface', 'dump', {})

local interfaces = {}

local specialized_interfaces = {modemmanager = 'openwisp-monitoring.modemmanager'}

function interfaces.find_default_gateway(routes)
  for i = 1, #routes do if routes[i].target == '0.0.0.0' then return routes[i].nexthop end end
  return nil
end

function interfaces.new_address_array(address, interface, family)
  local proto = interface['proto']
  if proto == 'dhcpv6' then proto = 'dhcp' end
  local new_address = {
    address = address['address'],
    mask = address['mask'],
    proto = proto,
    family = family,
    gateway = interfaces.find_default_gateway(interface.route)
  }
  return new_address
end

-- collect interface addresses
function interfaces.get_addresses(name)
  local addresses = {}
  local proto = nil
  local interface_list = interface_data['interface']
  local addresses_list = {}
  for _, interface in pairs(interface_list) do
    if interface['l3_device'] == name then
      for _, address in pairs(interface['ipv4-address']) do
        if not utils.has_value(addresses_list, address['address']) then
          table.insert(addresses_list, address['address'])
          local new_address = interfaces.new_address_array(address, interface, 'ipv4')
          table.insert(addresses, new_address)
        end
      end
      for _, address in pairs(interface['ipv6-address']) do
        if not utils.has_value(addresses_list, address['address']) then
          table.insert(addresses_list, address['address'])
          local new_address = interfaces.new_address_array(address, interface, 'ipv6')
          table.insert(addresses, new_address)
        end
      end
    end
  end
  for i = 1, #nixio_data do
    if nixio_data[i].name == name then
      if not utils.is_excluded(name) then
        local family = nixio_data[i].family
        local addr = nixio_data[i].addr
        if family == 'inet' then
          family = 'ipv4'
          -- Since we don't already know this from the dump, we can
          -- consider this dynamically assigned, this is the case for
          -- example for OpenVPN interfaces, which get their address
          -- from the DHCP server embedded in OpenVPN
          proto = 'dhcp'
        elseif family == 'inet6' then
          family = 'ipv6'
          if utils.starts_with(addr, 'fe80') then
            proto = 'static'
          else
            -- LuaFormatter off
            local ula_prefix = uci_cursor.get('network', 'globals', 'ula_prefix') or '' -- luacheck: ignore
            -- LuaFormatter on
            if ula_prefix then ula_prefix = ula_prefix:sub(0, 13) end
            if utils.starts_with(addr, ula_prefix) then
              proto = 'static'
            else
              proto = 'dhcp'
            end
          end
        end
        if family == 'ipv4' or family == 'ipv6' then
          if not utils.has_value(addresses_list, addr) then
            table.insert(addresses,
              {address = addr, mask = nixio_data[i].prefix, proto = proto, family = family})
          end
        end
      end
    end
  end
  return addresses
end

function interfaces.get_network_devices()
  local devices = {}
  uci_cursor:foreach('network', 'device', function(uci_device)
    local device = {}
    for key, value in pairs(uci_device) do if not string.match(key, '^%.') then device[key] = value end end
    devices[uci_device['name']] = device
  end)
  return devices
end

local network_devices = interfaces.get_network_devices()

function interfaces.get_interface_info(name, netjson_interface)
  local info = {dns_search = nil, dns_servers = nil}
  for _, interface in pairs(interface_data['interface']) do
    if interface['l3_device'] == name then
      if next(interface['dns-search']) then info.dns_search = interface['dns-search'] end
      if next(interface['dns-server']) then info.dns_servers = interface['dns-server'] end
      if netjson_interface.type == 'bridge' then
        -- On OpenWrt > 21, "stp" is present in the "device" section
        local device_name = interface['device']
        if device_name and network_devices[device_name] then
          info.stp = network_devices[device_name]['stp']
        else
          info.stp = uci_cursor.get('network', interface['interface'], 'stp')
        end
        info.stp = info.stp == '1'
      end
      -- collect specialized info if available
      local plugin = specialized_interfaces[interface.proto]
      if plugin then
        local collect = require(plugin)
        info.specialized = collect(uci_cursor, interface)
      end
    end
  end
  return info
end

function interfaces.get_vpn_interfaces()
  -- only openvpn supported for now
  local items = uci_cursor:get_all('openvpn')
  local vpn_interfaces = {}

  if utils.is_table_empty(items) then return {} end

  for _, config in pairs(items) do if config and config.dev then vpn_interfaces[config.dev] = true end end
  return vpn_interfaces
end

return interfaces
