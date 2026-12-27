.PHONY: check test test-vm test-vm-upgrade lint-ansible lint-shell
check: test lint-ansible lint-shell

test:
	python3 -m unittest discover -s tests

# Not part of check: they create a virtual machine and need Lima. Run one at a time.
test-vm:
	tests/vm.sh

test-vm-upgrade:
	tests/vm-upgrade.sh

lint-ansible:
	ANSIBLE_CONFIG=ansible/ansible.cfg ansible-lint

lint-shell:
	shellcheck -x -P SCRIPTDIR scripts/*.sh scripts/on-pi/*.sh tests/*.sh examples/k8s-readonly-access/*.sh
