Vagrant.configure("2") do |config|
  config.vm.box = "debian/bookworm64"

  # 2 GB para cada máquina: con la memoria por defecto, apt se quedaba sin RAM
  config.vm.provider "virtualbox" do |vb|
    vb.memory = 2048
  end

  config.vm.define "dns" do |dns|
    dns.vm.hostname = "dns.borja.test"
    dns.vm.network "private_network", ip: "192.168.57.5"
    dns.vm.provision "shell", path: "provision/dns.sh"
  end

  config.vm.define "negocio" do |negocio|
    negocio.vm.hostname = "negocio.borja.test"
    negocio.vm.network "private_network", ip: "192.168.57.7"
    negocio.vm.provision "shell", path: "provision/negocio.sh"
  end

  config.vm.define "ldap" do |ldap|
    ldap.vm.hostname = "ldap.borja.test"
    ldap.vm.network "private_network", ip: "192.168.57.8"
    ldap.vm.provision "shell", path: "provision/ldap.sh"
  end
end