import 'package:be_on_top/state/versus/versusEvent.dart';
import 'package:be_on_top/state/versus/versusState.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class VersusBloc extends Bloc<VersusEvent, VersusState> {
  VersusBloc({required VersusState initialState}) : super(initialState) {
    on<AddOpponentEvent>(_onAddOpponent);
    on<RemoveOpponentEvent>(_onRemoveOpponent);
  }

  void _onAddOpponent(AddOpponentEvent event, Emitter<VersusState> emit) {
    emit(
      state.copyWith(
        null,
        state.updateCnt + 1,
        null,
        opponents: [...state.opponents, event.route],
      ),
    );
  }

  void _onRemoveOpponent(RemoveOpponentEvent event, Emitter<VersusState> emit) {
    final opponents = List.of(state.opponents)..remove(event.route);
    emit(state.copyWith(null, state.updateCnt + 1, null, opponents: opponents));
  }
}
