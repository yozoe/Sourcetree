import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../git/git.dart';
import '../presentation/design_tokens.dart';

/// 中文：从 Git 的短跟踪引用识别唯一匹配的已配置远端；名称有歧义时交由用户指定目标。
/// English: Resolves a short tracking ref only when exactly one configured remote matches.
String? pushTrackingRemote(String? ref, List<String> remotes) {
  if (ref == null) return null;
  String? match;
  for (final remote in remotes) {
    if (!ref.startsWith('$remote/') || ref.length <= remote.length + 1) {
      continue;
    }
    if (match != null) return null;
    match = remote;
  }
  return match;
}

class RepositoryPushDialog extends StatefulWidget {
  const RepositoryPushDialog({
    super.key,
    required this.localBranches,
    required this.head,
    this.initialBranch,
    required this.remoteNames,
    required this.remoteBranchesByRemote,
    required this.selectedRemote,
    required this.initialRemoteUrl,
    required this.onRemoteChanged,
  });

  final List<GitLocalBranch> localBranches;
  final GitBranchStatus? head;

  /// 中文：要预选并置顶的本地分支；为空时预选当前分支。
  /// English: Local branch to preselect and list first; null preselects the
  /// current branch.
  final String? initialBranch;
  final List<String> remoteNames;
  final Map<String, List<String>> remoteBranchesByRemote;
  final String selectedRemote;
  final String? initialRemoteUrl;
  final Future<String?> Function(String remoteName) onRemoteChanged;

  /// 中文：创建此次推送独有的选择和输入状态。
  /// English: Keeps selections and inputs scoped to this push dialog.
  @override
  State<RepositoryPushDialog> createState() => _RepositoryPushDialogState();
}

class _RepositoryPushDialogState extends State<RepositoryPushDialog> {
  final _selectedBranches = <String>{};
  late final List<GitLocalBranch> _branches;
  String? _currentBranch;
  int _urlRequest = 0;
  final _destinationControllers = <String, TextEditingController>{};
  final _trackingBranches = <String>{};
  late String _selectedRemote;
  String? _remoteUrl;
  bool _isLoadingRemoteUrl = false;
  bool _pushTags = false;

  /// 中文：初始化推送表格的目标分支与远端地址；预选 [RepositoryPushDialog.initialBranch]
  /// 或当前分支，并把预选分支放在第一行。
  /// English: Initializes destinations and the selected remote URL. Preselects
  /// [RepositoryPushDialog.initialBranch] or the current branch and lists it
  /// first.
  @override
  void initState() {
    super.initState();
    _selectedRemote = widget.selectedRemote;
    _remoteUrl = widget.initialRemoteUrl;
    final head = widget.head;
    if (head != null &&
        !head.isDetached &&
        !head.isUnborn &&
        widget.localBranches.any((branch) => branch.name == head.head)) {
      _currentBranch = head.head;
    }
    final initialBranch = widget.initialBranch;
    final preselected =
        widget.localBranches.any((branch) => branch.name == initialBranch)
        ? initialBranch
        : _currentBranch;
    if (preselected != null) _selectedBranches.add(preselected);
    final leading = [preselected, _currentBranch];
    _branches = [
      for (final name in leading.toSet())
        ...widget.localBranches.where((branch) => branch.name == name),
      ...widget.localBranches.where((branch) => !leading.contains(branch.name)),
    ];
    for (final branch in _branches) {
      final destination = _defaultDestination(branch, _selectedRemote);
      _destinationControllers[branch.name] = TextEditingController(
        text: destination,
      );
      if (_upstreamDestination(branch, _selectedRemote) != null) {
        _trackingBranches.add(branch.name);
      }
    }
  }

  /// 中文：使用所选远端上已配置的上游名称，否则建议同名目标。
  /// English: Suggests the existing upstream on this remote or a same-name destination.
  String _defaultDestination(GitLocalBranch branch, String remote) =>
      _upstreamDestination(branch, remote) ?? branch.name;

  /// 中文：提取匹配远端的上游分支路径，保留分支名中的斜杠。
  /// English: Extracts the upstream path on this remote, preserving slashes in the branch name.
  String? _upstreamDestination(GitLocalBranch branch, String remote) =>
      pushTrackingRemote(branch.upstream, widget.remoteNames) == remote
      ? branch.upstream!.substring(remote.length + 1)
      : null;

  /// 中文：释放远程目标分支输入框所持有的控制器。
  /// English: Releases controllers owned by remote destination inputs.
  @override
  void dispose() {
    for (final controller in _destinationControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// 中文：返回当前远端下可快速选择的目标分支，并保留本地同名新建目标。
  /// English: Returns destination branches that can be picked quickly for the
  /// selected remote, retaining the same-name branch as a new-target default.
  List<String> _remoteDestinationOptions(GitLocalBranch branch) {
    final options = <String>{
      branch.name,
      _defaultDestination(branch, _selectedRemote),
      ...?widget.remoteBranchesByRemote[_selectedRemote],
    }.toList()..sort();
    return options;
  }

  /// 中文：切换推送远端并异步读取其地址，不改变用户已勾选的本地分支。
  /// English: Changes the push remote and reads its URL asynchronously without
  /// changing the local branches selected by the user.
  Future<void> _changeRemote(String remoteName) async {
    if (remoteName == _selectedRemote) return;
    final previousRemote = _selectedRemote;
    final request = ++_urlRequest;
    setState(() {
      _selectedRemote = remoteName;
      _isLoadingRemoteUrl = true;
      _remoteUrl = null;
      for (final branch in _branches) {
        final controller = _destinationControllers[branch.name]!;
        final previous = controller.text.trim();
        if (previous == _defaultDestination(branch, previousRemote) ||
            !(widget.remoteBranchesByRemote[remoteName]?.contains(previous) ??
                false)) {
          controller.text = _defaultDestination(branch, remoteName);
        }
        if (_upstreamDestination(branch, remoteName) ==
            controller.text.trim()) {
          _trackingBranches.add(branch.name);
        } else {
          _trackingBranches.remove(branch.name);
        }
      }
    });
    try {
      final remoteUrl = await widget.onRemoteChanged(remoteName);
      if (!mounted || request != _urlRequest) return;
      setState(() {
        _remoteUrl = remoteUrl;
        _isLoadingRemoteUrl = false;
      });
    } on Object {
      // A failed read should not leave the dialog in a permanent loading
      // state; a later remote change can retry the lookup.
      if (!mounted || request != _urlRequest) return;
      setState(() {
        _remoteUrl = null;
        _isLoadingRemoteUrl = false;
      });
    }
  }

  /// 中文：提交当前勾选的分支映射、跟踪设置和标签选项。
  /// English: Returns selected mappings, tracking settings, and the tag option.
  void _submit() {
    final branches = [
      for (final branch in widget.localBranches)
        if (_selectedBranches.contains(branch.name))
          GitPushBranch(
            localBranch: branch.name,
            remoteBranch:
                _destinationControllers[branch.name]?.text.trim() ??
                branch.name,
            trackRemote: _trackingBranches.contains(branch.name),
          ),
    ];
    if (branches.isEmpty && !_pushTags) return;
    Navigator.of(context).pop(
      GitPushOptions(
        remoteName: _selectedRemote,
        branches: branches,
        pushTags: _pushTags,
      ),
    );
  }

  /// 中文：切换表头选择框，只更新当前面板的推送范围。
  /// English: Toggles the branch selection for this dialog.
  void _toggleAll(bool allSelected) {
    setState(() {
      if (allSelected) {
        _selectedBranches.clear();
        _trackingBranches.clear();
      } else {
        _selectedBranches.addAll(_branches.map((branch) => branch.name));
      }
    });
  }

  /// 中文：显示本地分支、可编辑的推送目标及上游设置。
  /// English: Renders a local ref, its editable push destination and tracking option.
  Widget _buildBranchRow(
    BuildContext context,
    GitLocalBranch branch,
    double scale,
  ) {
    final name = branch.name;
    final selected = _selectedBranches.contains(name);
    final current = name == _currentBranch;
    final colors = GitDesktopColors.of(context);
    final theme = Theme.of(context);
    final controller = _destinationControllers[name]!;
    return ColoredBox(
      color: selected ? colors.bgSelected : colors.bgPanel,
      child: _PushColumns(
        scale: scale,
        select: Checkbox(
          semanticLabel: '推送分支 $name',
          value: selected,
          visualDensity: VisualDensity.compact,
          onChanged: (value) => setState(() {
            if (value == true) {
              _selectedBranches.add(name);
            } else {
              _selectedBranches.remove(name);
              _trackingBranches.remove(name);
            }
          }),
        ),
        local: Row(
          children: [
            Flexible(
              child: Tooltip(
                message: name,
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: current ? FontWeight.w600 : null,
                  ),
                ),
              ),
            ),
            if (current) ...[
              const SizedBox(width: GitDesktopSpace.s6),
              Text(
                '当前',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.accentText,
                ),
              ),
            ],
          ],
        ),
        destination: selected
            ? TextField(
                controller: controller,
                style: theme.textTheme.bodySmall,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '目标分支',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: GitDesktopSpace.s8,
                    vertical: GitDesktopSpace.s4,
                  ),
                  suffixIconConstraints: const BoxConstraints.tightFor(
                    width: GitDesktopSize.controlMd,
                  ),
                  suffixIcon: PopupMenuButton<String>(
                    tooltip: '选择已有远程分支',
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      GitDesktopIcons.chevronDown,
                      size: GitDesktopSize.iconMd,
                    ),
                    onSelected: (value) =>
                        setState(() => controller.text = value),
                    itemBuilder: (_) => [
                      for (final option in _remoteDestinationOptions(branch))
                        PopupMenuItem(value: option, child: Text(option)),
                    ],
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: GitDesktopSpace.s8,
                ),
                child: Text(
                  controller.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ),
        track: Tooltip(
          message: '推送后将本地分支设为该远端分支的上游',
          child: Checkbox(
            semanticLabel: '跟踪 $name 的目标分支',
            value: _trackingBranches.contains(name),
            visualDensity: VisualDensity.compact,
            onChanged: selected
                ? (value) => setState(() {
                    if (value == true) {
                      _trackingBranches.add(name);
                    } else {
                      _trackingBranches.remove(name);
                    }
                  })
                : null,
          ),
        ),
      ),
    );
  }

  /// 中文：构建表头和可滚动分支列表，窄窗和大字号下允许横向滚动。
  /// English: Keeps headers aligned with scrollable branch mappings at any text scale.
  Widget _branchTable(BuildContext context, double scale) {
    final colors = GitDesktopColors.of(context);
    final allSelected =
        _branches.isNotEmpty && _selectedBranches.length == _branches.length;
    final rowHeight = (GitDesktopSize.controlMd + GitDesktopSpace.s8) * scale;
    return LayoutBuilder(
      builder: (context, bounds) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Container(
          width: math.max(bounds.maxWidth, 420 * scale),
          height: rowHeight * (1 + _branches.length.clamp(1, 7)) + 2,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
          ),
          child: Column(
            children: [
              Container(
                height: rowHeight,
                color: colors.bgToolbar,
                child: DefaultTextStyle(
                  style: Theme.of(context).textTheme.labelMedium!,
                  child: _PushColumns(
                    scale: scale,
                    select: Tooltip(
                      message: '全选分支',
                      child: Checkbox(
                        semanticLabel: '全选分支',
                        tristate: true,
                        visualDensity: VisualDensity.compact,
                        value: _selectedBranches.isEmpty
                            ? false
                            : allSelected
                            ? true
                            : null,
                        onChanged: _branches.isEmpty
                            ? null
                            : (_) => _toggleAll(allSelected),
                      ),
                    ),
                    local: const Text('本地分支'),
                    destination: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: GitDesktopSpace.s8,
                      ),
                      child: Text('远端分支'),
                    ),
                    track: const Center(child: Text('跟踪')),
                  ),
                ),
              ),
              Expanded(
                child: _branches.isEmpty
                    ? const Center(child: Text('没有可推送的本地分支。'))
                    : ListView.builder(
                        primary: false,
                        itemExtent: rowHeight,
                        itemCount: _branches.length,
                        itemBuilder: (context, i) =>
                            _buildBranchRow(context, _branches[i], scale),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 中文：显示远端、分支映射和确认操作，仅在用户确认后返回推送选项。
  /// English: Shows remote and branch mappings and returns options only on confirmation.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = GitDesktopColors.of(context);
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(12) / 12,
    );
    final url = _isLoadingRemoteUrl ? '正在读取远端地址…' : _remoteUrl ?? '未读取到远端地址';
    final canSubmit =
        (_selectedBranches.isNotEmpty || _pushTags) &&
        _selectedBranches.every(
          (name) => _destinationControllers[name]!.text.trim().isNotEmpty,
        );
    final remotePicker = DropdownButtonFormField<String>(
      key: ValueKey(_selectedRemote),
      initialValue: _selectedRemote,
      isExpanded: true,
      decoration: const InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: GitDesktopSpace.s8,
          vertical: GitDesktopSpace.s8,
        ),
      ),
      items: [
        for (final remote in widget.remoteNames)
          DropdownMenuItem(
            value: remote,
            child: Text(remote, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (remote) {
        if (remote != null) unawaited(_changeRemote(remote));
      },
    );
    final address = Tooltip(
      message: url,
      child: Text(
        url,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(color: colors.textMuted),
      ),
    );
    return Dialog(
      insetPadding: const EdgeInsets.all(GitDesktopSpace.s16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: Padding(
          padding: const EdgeInsets.all(GitDesktopSpace.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('推送', style: theme.textTheme.titleLarge),
              const SizedBox(height: GitDesktopSpace.s12),
              Flexible(
                child: LayoutBuilder(
                  builder: (context, available) {
                    final scrollBody = available.maxHeight < 210 * scale;
                    final table = _branchTable(context, scale);
                    final body = Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('目标远端', style: theme.textTheme.labelMedium),
                        const SizedBox(height: GitDesktopSpace.s4),
                        LayoutBuilder(
                          builder: (_, bounds) => bounds.maxWidth < 430 * scale
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    remotePicker,
                                    const SizedBox(height: GitDesktopSpace.s4),
                                    address,
                                  ],
                                )
                              : Row(
                                  children: [
                                    SizedBox(
                                      width: 144 * scale,
                                      child: remotePicker,
                                    ),
                                    const SizedBox(width: GitDesktopSpace.s12),
                                    Expanded(child: address),
                                  ],
                                ),
                        ),
                        const SizedBox(height: GitDesktopSpace.s12),
                        if (scrollBody) table else Flexible(child: table),
                        const SizedBox(height: GitDesktopSpace.s4),
                        CheckboxListTile(
                          value: _pushTags,
                          onChanged: (value) =>
                              setState(() => _pushTags = value == true),
                          title: Text(
                            '推送所有标签',
                            style: theme.textTheme.bodySmall,
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                          visualDensity: VisualDensity.compact,
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                        ),
                      ],
                    );
                    return scrollBody
                        ? SingleChildScrollView(child: body)
                        : body;
                  },
                ),
              ),
              const Divider(),
              const SizedBox(height: GitDesktopSpace.s8),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: GitDesktopSpace.s8,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: canSubmit ? _submit : null,
                    child: const Text('推送'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 中文：为单个提交选择远端和目标分支，仅在确认后返回推送选项。
/// English: Picks the remote and destination branch for one commit and returns
/// push options only on confirmation.
class PushRevisionDialog extends StatefulWidget {
  const PushRevisionDialog({
    super.key,
    required this.objectId,
    required this.shortObjectId,
    required this.subject,
    required this.remoteNames,
    this.upstream,
    this.localBranch,
  });

  final String objectId;
  final String shortObjectId;
  final String subject;
  final List<String> remoteNames;
  final String? upstream;
  final String? localBranch;

  /// 中文：创建此次修订版本推送独有的输入状态。
  /// English: Keeps the destination input scoped to this dialog.
  @override
  State<PushRevisionDialog> createState() => _PushRevisionDialogState();
}

class _PushRevisionDialogState extends State<PushRevisionDialog> {
  late String _remote;
  late final TextEditingController _destination;

  /// 中文：默认使用当前分支的上游，否则使用 origin 和同名分支。
  /// English: Defaults to the current upstream, else origin and the same name.
  @override
  void initState() {
    super.initState();
    _remote =
        pushTrackingRemote(widget.upstream, widget.remoteNames) ??
        (widget.remoteNames.contains('origin')
            ? 'origin'
            : widget.remoteNames.first);
    _destination = TextEditingController(text: _defaultDestination(_remote));
  }

  /// 中文：返回指定远端的默认目标分支；游离 HEAD 时留空由用户填写。
  /// English: Returns the default branch on a remote, empty for detached HEAD.
  String _defaultDestination(String remote) =>
      pushTrackingRemote(widget.upstream, widget.remoteNames) == remote
      ? widget.upstream!.substring(remote.length + 1)
      : widget.localBranch ?? '';

  /// 中文：释放目标分支输入框的控制器。
  /// English: Releases the destination input controller.
  @override
  void dispose() {
    _destination.dispose();
    super.dispose();
  }

  /// 中文：返回用户确认的提交与远端目标。
  /// English: Returns the confirmed commit and remote destination.
  void _submit() => Navigator.of(context).pop(
    GitPushRevisionOptions(
      remoteName: _remote,
      remoteBranch: _destination.text.trim(),
      objectId: widget.objectId,
    ),
  );

  /// 中文：显示提交、远端目标和推送范围说明。
  /// English: Shows the commit, its destination, and the scope of the push.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canSubmit = _destination.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('推送修订版本'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${widget.shortObjectId}  ${widget.subject}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: GitDesktopSpace.s8),
              Text(
                '只推送此提交及其之前的提交，之后的提交不会推送。不会强制覆盖远端分支。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: GitDesktopColors.of(context).textMuted,
                ),
              ),
              const SizedBox(height: GitDesktopSpace.s16),
              DropdownButtonFormField<String>(
                initialValue: _remote,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '目标远端'),
                items: [
                  for (final remote in widget.remoteNames)
                    DropdownMenuItem(
                      value: remote,
                      child: Text(remote, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (remote) {
                  if (remote == null || remote == _remote) return;
                  setState(() {
                    if (_destination.text.trim() ==
                        _defaultDestination(_remote)) {
                      _destination.text = _defaultDestination(remote);
                    }
                    _remote = remote;
                  });
                },
              ),
              const SizedBox(height: GitDesktopSpace.s12),
              TextField(
                controller: _destination,
                decoration: const InputDecoration(labelText: '远端分支'),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) {
                  if (canSubmit) _submit();
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: canSubmit ? _submit : null,
          child: const Text('推送'),
        ),
      ],
    );
  }
}

class _PushColumns extends StatelessWidget {
  const _PushColumns({
    required this.scale,
    required this.select,
    required this.local,
    required this.destination,
    required this.track,
  });
  final double scale;
  final Widget select, local, destination, track;

  /// 中文：使用同一组列宽对齐表头、勾选框、分支名和跟踪设置。
  /// English: Shares column sizing between headers and editable branch rows.
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: GitDesktopSize.toolbarButton, child: select),
      Expanded(child: local),
      const SizedBox(width: GitDesktopSpace.s8),
      Expanded(child: destination),
      SizedBox(width: GitDesktopSize.toolbarButton * scale, child: track),
    ],
  );
}
