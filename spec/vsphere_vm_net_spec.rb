require "spec_helper"
require "chef/knife/vsphere_vm_net"

describe Chef::Knife::VsphereVmNet do
  include_context "stub_vm_search"

  let(:vm) { double("VM", config: double(hardware: double(device: devices))) }
  let(:task) { double("Task", wait_for_completion: true) }
  let(:devices) do
    [
      RbVmomi::VIM.VirtualVmxnet3(
        key: 1,
        deviceInfo: RbVmomi::VIM.Description(label: "Network adapter 1", summary: "network 1"),
        connectable: RbVmomi::VIM.VirtualDeviceConnectInfo(startConnected: false, allowGuestControl: false, connected: true)
      ),
      RbVmomi::VIM.VirtualE1000(
        key: 2,
        deviceInfo: RbVmomi::VIM.Description(label: "Network adapter 2", summary: "network 2"),
        connectable: RbVmomi::VIM.VirtualDeviceConnectInfo(startConnected: true, allowGuestControl: true, connected: false)
      ),
    ]
  end

  %w{up down}.each do |state|
    it "sets all adapters #{state} without changing their type or other connection settings" do
      subject.name_args = [state, "vm"]
      expect(vm).to receive(:ReconfigVM_Task).twice do |args|
        change = args[:spec].deviceChange.first
        device = change.device
        original = devices.find { |adapter| adapter.key == device.key }

        expect(change.operation).to eq(:edit)
        expect(device).to equal(original)
        expect(device.connectable.connected).to eq(state == "up")
        expect(device.connectable.startConnected).to eq(device.key == 2)
        expect(device.connectable.allowGuestControl).to eq(device.key == 2)
        task
      end

      subject.run
    end
  end

  it "rejects an invalid state before looking up the VM" do
    subject.name_args = %w{invalid vm}
    expect(subject).not_to receive(:get_vm_by_name)
    expect { subject.run }.to raise_error(SystemExit)
  end
end
